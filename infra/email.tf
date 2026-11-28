# Azure Communication Services Email with a free Azure-managed sender domain.
# Limits: 5 emails a minute and 10 an hour, enough for urgent alerts and one daily summary.
resource "azurerm_email_communication_service" "email" {
  name                = "ecs-${var.prefix}"
  resource_group_name = local.rg
  data_location       = "UK"
  tags                = local.tags
}

resource "azurerm_email_communication_service_domain" "azure" {
  name              = "AzureManagedDomain"
  email_service_id  = azurerm_email_communication_service.email.id
  domain_management = "AzureManaged"
}

resource "azurerm_communication_service" "acs" {
  name                = "acs-${var.prefix}"
  resource_group_name = local.rg
  data_location       = "UK"
  tags                = local.tags
}

resource "azurerm_communication_service_email_domain_association" "link" {
  communication_service_id = azurerm_communication_service.acs.id
  email_service_domain_id  = azurerm_email_communication_service_domain.azure.id
}
