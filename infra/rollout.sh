#!/usr/bin/env bash
# Rolling deploy: restart the app on one scale set VM at a time, so the site stays up.
# Each restart pulls the image tagged :live. Stops at the first VM that fails its health check.
# Usage: ./infra/rollout.sh <resource-group> <scale-set-name>
set -euo pipefail

rg="${1:?resource group}"
vmss="${2:?scale set name}"

mapfile -t vms < <(az vmss list-instances -g "$rg" -n "$vmss" --query "[].name" -o tsv)
echo "Rolling out to ${#vms[@]} VMs: ${vms[*]}"

for vm in "${vms[@]}"; do
  echo "== $vm"
  result=$(az vm run-command invoke -g "$rg" -n "$vm" --command-id RunShellScript \
    --scripts 'cloud-init status --wait >/dev/null || true  # a brand-new VM may still be installing Docker
systemctl restart inquiry-web inquiry-worker
for i in $(seq 1 30); do
  if curl -fsS --max-time 2 http://localhost/healthz; then exit 0; fi
  sleep 5
done
echo "HEALTH CHECK FAILED"; exit 1' \
    --query "value[0].message" -o tsv)
  echo "$result"
  if grep -q "HEALTH CHECK FAILED" <<<"$result"; then
    echo "Stopping rollout: $vm is unhealthy. The other VMs are still serving the old version." >&2
    exit 1
  fi
done
echo "Rollout complete."
