# The only secret in the project: the staff page password, generated here and read by the app at start-up.
resource "random_password" "staff" {
  length  = 24
  special = false
}

resource "azurerm_key_vault" "app" {
  name                       = "kv-${var.prefix}-app"
  resource_group_name        = local.rg
  location                   = local.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = false
  tags                       = local.tags
}

resource "azurerm_key_vault_secret" "staff_password" {
  name         = "staff-password"
  value        = random_password.staff.result
  key_vault_id = azurerm_key_vault.app.id
}
