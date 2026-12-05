# Workload identity: trust tokens that the cluster issues to the "inquiry" service account in each
# namespace, so those pods sign in as Project 4's app identity. Created one at a time: Azure rejects
# two credential changes on the same identity at once.
resource "azurerm_federated_identity_credential" "dev" {
  name                      = "aks-inquiry-dev"
  user_assigned_identity_id = data.azurerm_user_assigned_identity.app.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = azurerm_kubernetes_cluster.aks.oidc_issuer_url
  subject                   = "system:serviceaccount:inquiry-dev:inquiry"
}

resource "azurerm_federated_identity_credential" "prod" {
  name                      = "aks-inquiry-prod"
  user_assigned_identity_id = data.azurerm_user_assigned_identity.app.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = azurerm_kubernetes_cluster.aks.oidc_issuer_url
  subject                   = "system:serviceaccount:inquiry-prod:inquiry"
  depends_on                = [azurerm_federated_identity_credential.dev]
}

# dev gets its own free database on Project 4's server; prod uses Project 4's "inquiries"
resource "azapi_resource" "db_dev" {
  type                      = "Microsoft.Sql/servers/databases@2024-05-01-preview"
  name                      = "inquiries-dev"
  parent_id                 = data.azurerm_mssql_server.sql.id
  location                  = local.location
  tags                      = local.tags
  schema_validation_enabled = false
  body = {
    sku = { name = "GP_S_Gen5_2", tier = "GeneralPurpose", family = "Gen5", capacity = 2 }
    properties = {
      useFreeLimit                = true
      freeLimitExhaustionBehavior = "AutoPause"
      autoPauseDelay              = 60
    }
  }
}
