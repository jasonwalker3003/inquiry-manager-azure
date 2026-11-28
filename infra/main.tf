data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "rg" {
  name = "rg-${var.prefix}"
}

locals {
  rg       = data.azurerm_resource_group.rg.name
  location = var.location
  tags = {
    project    = "inquiry-manager"
    managed-by = "terraform"
  }
}

# The identity every scale set VM uses to reach SQL, Storage, OpenAI, Search, Email and Key Vault.
resource "azurerm_user_assigned_identity" "app" {
  name                = "id-${var.prefix}-app"
  resource_group_name = local.rg
  location            = local.location
  tags                = local.tags
}

locals {
  # Who gets which data role on what. Built-in role names, scoped to one resource each.
  role_assignments = {
    app-blob   = { principal = azurerm_user_assigned_identity.app.principal_id, role = "Storage Blob Data Contributor", scope = azapi_resource.storage.id }
    app-queue  = { principal = azurerm_user_assigned_identity.app.principal_id, role = "Storage Queue Data Contributor", scope = azapi_resource.storage.id }
    app-openai = { principal = azurerm_user_assigned_identity.app.principal_id, role = "Cognitive Services OpenAI User", scope = azurerm_cognitive_account.openai.id }
    app-search = { principal = azurerm_user_assigned_identity.app.principal_id, role = "Search Index Data Reader", scope = azurerm_search_service.search.id }
    app-email  = { principal = azurerm_user_assigned_identity.app.principal_id, role = "Communication and Email Service Owner", scope = azurerm_communication_service.acs.id }
    app-kv     = { principal = azurerm_user_assigned_identity.app.principal_id, role = "Key Vault Secrets User", scope = azurerm_key_vault.app.id }
    me-search  = { principal = var.admin_object_id, role = "Search Index Data Contributor", scope = azurerm_search_service.search.id }
    me-openai  = { principal = var.admin_object_id, role = "Cognitive Services OpenAI User", scope = azurerm_cognitive_account.openai.id }
    me-kv      = { principal = var.admin_object_id, role = "Key Vault Secrets User", scope = azurerm_key_vault.app.id }
  }
}

resource "azurerm_role_assignment" "data" {
  for_each             = local.role_assignments
  principal_id         = each.value.principal
  role_definition_name = each.value.role
  scope                = each.value.scope
}
