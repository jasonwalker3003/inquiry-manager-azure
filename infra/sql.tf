# Azure SQL with Microsoft Entra ID sign-in only: there is no SQL password anywhere.
# Lab shortcut: the app's managed identity is the server's Entra admin, so the app can create its own
# tables. In production, an admin group would own the server and the app would get a least-privilege user.
resource "azurerm_mssql_server" "sql" {
  name                          = "sql-${var.prefix}"
  resource_group_name           = local.rg
  location                      = local.location
  version                       = "12.0"
  minimum_tls_version           = "1.2"
  public_network_access_enabled = false
  # Proxy keeps every connection on 1433; the default (Redirect) also needs ports 11000-11999
  connection_policy = "Proxy"
  tags              = local.tags

  azuread_administrator {
    login_username              = azurerm_user_assigned_identity.app.name
    object_id                   = azurerm_user_assigned_identity.app.principal_id
    azuread_authentication_only = true
  }
}

# The free offer (100,000 vCore seconds and 32 GB a month), serverless with auto-pause.
# AutoPause: if the free allowance runs out, the database pauses until next month instead of billing.
resource "azapi_resource" "db" {
  type                      = "Microsoft.Sql/servers/databases@2024-05-01-preview"
  name                      = "inquiries"
  parent_id                 = azurerm_mssql_server.sql.id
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
