# Azure OpenAI: Entra ID sign-in only (no API keys).
resource "azurerm_cognitive_account" "openai" {
  name                          = "oai-${var.prefix}"
  resource_group_name           = local.rg
  location                      = local.location
  kind                          = "OpenAI"
  sku_name                      = "S0"
  custom_subdomain_name         = "oai-${var.prefix}"
  local_auth_enabled            = false
  public_network_access_enabled = true
  tags                          = local.tags
}

resource "azurerm_cognitive_deployment" "chat" {
  name                 = "chat"
  cognitive_account_id = azurerm_cognitive_account.openai.id
  model {
    format  = "OpenAI"
    name    = var.chat_model.name
    version = var.chat_model.version
  }
  sku {
    name     = var.chat_model.sku
    capacity = var.chat_model.capacity
  }
}

resource "azurerm_cognitive_deployment" "embed" {
  name                 = "embed"
  cognitive_account_id = azurerm_cognitive_account.openai.id
  model {
    format  = "OpenAI"
    name    = var.embedding_model.name
    version = var.embedding_model.version
  }
  sku {
    name     = var.embedding_model.sku
    capacity = var.embedding_model.capacity
  }
  depends_on = [azurerm_cognitive_deployment.chat] # one deployment at a time, or Azure rejects the second
}

# Azure AI Search, Free tier: one per subscription, 50 MB, 3 indexes. Keys disabled; roles only.
resource "azurerm_search_service" "search" {
  name                         = "srch-${var.prefix}"
  resource_group_name          = local.rg
  location                     = local.location
  sku                          = "free"
  local_authentication_enabled = false
  tags                         = local.tags
}
