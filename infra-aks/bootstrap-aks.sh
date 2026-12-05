#!/usr/bin/env bash
# One-off additions to Project 4's bootstrap for Project 5: resource providers, a federated credential
# for the "production" GitHub environment, and the pipeline's extra permissions.
# Run from the repo root after: source ~/p4.env && az login
set -euo pipefail

: "${P4_RG:?Run: source ~/p4.env}" "${P4_REPO:?}" "${GH_OWNER:?}" "${P3_RG:?}"
sub_id=$(az account show --query id -o tsv)

echo "== Resource providers"
for ns in Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.OperationsManagement Microsoft.Monitor; do
  az provider register --namespace "$ns" --output none
done

echo "== Pipeline identity"
app_id=$(az ad app list --display-name "github-$P4_REPO" --query "[0].appId" -o tsv)
[ -n "$app_id" ] || { echo "Run Project 4's infra/bootstrap.sh first" >&2; exit 1; }
sp_id=$(az ad sp show --id "$app_id" --query id -o tsv)

# A job that uses a GitHub environment gets a different token subject: add one for "production"
repo_json=$(curl -fsSL "https://api.github.com/repos/$GH_OWNER/$P4_REPO")
subject="repo:$GH_OWNER@$(jq -r '.owner.id' <<<"$repo_json")/$P4_REPO@$(jq -r '.id' <<<"$repo_json"):environment:production"
if ! az ad app federated-credential show --id "$app_id" --federated-credential-id production-environment --output none 2>/dev/null; then
  jq -n --arg s "$subject" \
    '{name:"production-environment", issuer:"https://token.actions.githubusercontent.com", subject:$s, audiences:["api://AzureADTokenExchange"]}' \
    > /tmp/fic-prod.json
  az ad app federated-credential create --id "$app_id" --parameters @/tmp/fic-prod.json --output none
  rm -f /tmp/fic-prod.json
fi
echo "Subject: $subject"

echo "== Pipeline permissions"
assign() {
  az role assignment create --assignee-object-id "$sp_id" --assignee-principal-type ServicePrincipal \
    --role "$1" --scope "$2" --output none
}
rg_scope="/subscriptions/$sub_id/resourceGroups"
assign "AcrPush" "$rg_scope/$P4_RG"                                       # push images
assign "Azure Kubernetes Service RBAC Cluster Admin" "$rg_scope/$P4_RG"   # helm and kubectl
assign "Azure Kubernetes Service Cluster User Role" "$rg_scope/$P4_RG"    # az aks get-credentials
assign "Role Based Access Control Administrator" "$rg_scope/$P3_RG"       # cluster identity on the AKS subnet

echo "Done."
