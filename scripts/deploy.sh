#!/usr/bin/env bash
# Deploy the app to one environment on AKS with Helm, smoke-test it, and roll back if it fails.
# Used by the pipeline, and runnable from your laptop (after az login and kubectl access).
# Usage: scripts/deploy.sh dev|prod <image-tag>
set -euo pipefail

env_name="${1:?dev or prod}"
tag="${2:?image tag, normally the commit SHA}"
case "$env_name" in dev | prod) ;; *) echo "Environment must be dev or prod" >&2; exit 2 ;; esac

RG="${RG:-rg-jwinq}"
AKS="${AKS:-aks-jwinq}"
ACR="${ACR:-acrjwinq}"
ns="inquiry-$env_name"
release="inquiry"

# 1. A stopped cluster costs nothing and can't be deployed to: say so and stop cleanly
state=$(az aks show -g "$RG" -n "$AKS" --query powerState.code -o tsv)
if [ "$state" != "Running" ]; then
  echo "::notice::Cluster $AKS is $state. Start it with: az aks start -g $RG -n $AKS"
  exit 0
fi

# 2. The shared entry point (one public IP for every environment)
kubectl apply -f k8s/platform/gateway.yaml
kubectl wait --for=condition=Programmed gateways.gateway.networking.k8s.io/public -n ingress --timeout=5m
ip=$(kubectl get gateways.gateway.networking.k8s.io public -n ingress -o jsonpath='{.status.addresses[0].value}')
host="inquiry-$env_name.$ip.nip.io"
[ "$env_name" = "prod" ] && host="inquiry.$ip.nip.io"

# 3. Azure settings from Project 4's Terraform outputs (no secrets: identity does the signing in)
values=$(mktemp)
trap 'rm -f "$values"' EXIT
terraform -chdir=infra output -json app_env |
  jq '{appEnv: ., workloadIdentity: {clientId: .AZURE_CLIENT_ID}}' > "$values"

# 4. Deploy and wait for every pod to pass its readiness probe
previous=$(helm history "$release" -n "$ns" --max 1 -o json 2>/dev/null | jq -r '.[0].revision // empty' || true)
echo "Deploying $tag to $ns (previous revision: ${previous:-none})"
deployed=true
helm upgrade --install "$release" chart/inquiry -n "$ns" --create-namespace \
  -f "chart/inquiry/values-$env_name.yaml" -f "$values" \
  --set image.repository="$ACR.azurecr.io/inquiry-manager" \
  --set image.tag="$tag" \
  --set route.hostname="$host" \
  --wait --timeout 10m || deployed=false

# 5. Smoke test through the gateway, exactly as a customer would arrive
healthy=false
if $deployed; then
  for _ in $(seq 1 12); do
    if curl -fsS -m 5 -H "Host: $host" "http://$ip/healthz" | grep -q '"status":"ok"' &&
      curl -fsS -m 5 -o /dev/null -H "Host: $host" "http://$ip/"; then
      healthy=true
      break
    fi
    sleep 5
  done
fi

if $healthy; then
  echo "Deployed $tag to $ns: http://$host"
  exit 0
fi

# 6. Something failed: put the previous version back
echo "::error::Deploy or smoke test failed in $ns"
if [ -n "$previous" ]; then
  helm rollback "$release" "$previous" -n "$ns" --wait --timeout 5m
  echo "Rolled back $ns to revision $previous"
else
  echo "First install failed: nothing to roll back to"
fi
exit 1
