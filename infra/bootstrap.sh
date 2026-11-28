#!/usr/bin/env bash
# One-off setup that Terraform can't do for itself: the resource groups, the state storage,
# resource provider registration and the GitHub pipeline's identity and permissions.
# Run from the repo root after: source ~/p4.env && az login
set -euo pipefail

: "${P4_PREFIX:?Run: source ~/p4.env}" "${P4_LOCATION:?}" "${P4_RG:?}" "${P4_TFSTATE_RG:?}" \
  "${P4_TFSTATE_SA:?}" "${P4_REPO:?}" "${GH_OWNER:?}" "${P3_RG:?}"

sub_id=$(az account show --query id -o tsv)
tenant_id=$(az account show --query tenantId -o tsv)

echo "== Resource providers (only needed once per subscription)"
for ns in Microsoft.Network Microsoft.Compute Microsoft.Storage Microsoft.Sql Microsoft.KeyVault \
  Microsoft.CognitiveServices Microsoft.Search Microsoft.Communication Microsoft.ManagedIdentity \
  Microsoft.Insights Microsoft.OperationalInsights Microsoft.AlertsManagement; do
  az provider register --namespace "$ns" --output none
done

echo "== Resource groups"
az group create -n "$P4_RG" -l "$P4_LOCATION" --tags project=inquiry-manager --output none
az group create -n "$P4_TFSTATE_RG" -l "$P4_LOCATION" --tags project=inquiry-manager --output none

echo "== Terraform state storage"
if ! az storage account show -n "$P4_TFSTATE_SA" -g "$P4_TFSTATE_RG" --output none 2>/dev/null; then
  az storage account create -n "$P4_TFSTATE_SA" -g "$P4_TFSTATE_RG" -l "$P4_LOCATION" \
    --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false --output none
fi
az storage account blob-service-properties update -n "$P4_TFSTATE_SA" -g "$P4_TFSTATE_RG" \
  --enable-versioning true --output none
az storage container create -n tfstate --account-name "$P4_TFSTATE_SA" --auth-mode login --output none 2>/dev/null \
  || az storage container create -n tfstate --account-name "$P4_TFSTATE_SA" --output none

echo "== Pipeline identity (OIDC, no secrets)"
app_name="github-$P4_REPO"
app_id=$(az ad app list --display-name "$app_name" --query "[0].appId" -o tsv)
if [ -z "$app_id" ]; then
  app_id=$(az ad app create --display-name "$app_name" --query appId -o tsv)
fi
az ad sp show --id "$app_id" --output none 2>/dev/null || az ad sp create --id "$app_id" --output none
sp_id=$(az ad sp show --id "$app_id" --query id -o tsv)

# GitHub's token subject includes the owner's and repo's numeric IDs (same as Projects 1-3)
repo_json=$(curl -fsSL "https://api.github.com/repos/$GH_OWNER/$P4_REPO")
owner_id=$(jq -r '.owner.id' <<<"$repo_json")
repo_id=$(jq -r '.id' <<<"$repo_json")
prefix="repo:$GH_OWNER@$owner_id/$P4_REPO@$repo_id"

for pair in "pull-requests:pull_request" "main-branch:ref:refs/heads/main"; do
  name="${pair%%:*}"
  subject="$prefix:${pair#*:}"
  if ! az ad app federated-credential show --id "$app_id" --federated-credential-id "$name" --output none 2>/dev/null; then
    jq -n --arg n "$name" --arg s "$subject" \
      '{name:$n, issuer:"https://token.actions.githubusercontent.com", subject:$s, audiences:["api://AzureADTokenExchange"]}' \
      > /tmp/fic.json
    az ad app federated-credential create --id "$app_id" --parameters @/tmp/fic.json --output none
    rm -f /tmp/fic.json
  fi
done

echo "== Pipeline permissions"
assign() {
  az role assignment create --assignee-object-id "$sp_id" --assignee-principal-type ServicePrincipal \
    --role "$1" --scope "$2" --output none
}
rg_scope="/subscriptions/$sub_id/resourceGroups"
assign "Contributor" "$rg_scope/$P4_RG"
assign "Contributor" "$rg_scope/$P4_TFSTATE_RG"
# Terraform gives the app's identity (and you) data roles, which needs permission to assign roles:
assign "Role Based Access Control Administrator" "$rg_scope/$P4_RG"
# Terraform writes the staff password into Key Vault:
assign "Key Vault Secrets Officer" "$rg_scope/$P4_RG"
# Project 3's network: join its subnets, add an NSG rule, link private DNS zones:
assign "Network Contributor" "$rg_scope/$P3_RG"

echo "== Your own permissions (for running Terraform from your laptop)"
me=$(az ad signed-in-user show --query id -o tsv)
# Owner manages resources but can't read or write secrets inside a vault: that's a separate data role
az role assignment create --assignee-object-id "$me" --assignee-principal-type User \
  --role "Key Vault Secrets Officer" --scope "$rg_scope/$P4_RG" --output none

echo
echo "Done. Add these as GitHub repository VARIABLES (Settings > Secrets and variables > Actions > Variables):"
echo "  AZURE_CLIENT_ID       = $app_id"
echo "  AZURE_TENANT_ID       = $tenant_id"
echo "  AZURE_SUBSCRIPTION_ID = $sub_id"
echo "  ADMIN_OBJECT_ID       = $(az ad signed-in-user show --query id -o tsv)"
echo "And this as a repository SECRET (Secrets tab), so it never appears in the public logs:"
echo "  STAFF_EMAIL           = (your email address)"
