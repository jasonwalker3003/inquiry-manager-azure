data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "rg" {
  name = "rg-${var.prefix}"
}

# Project 4's services, reused as they are
data "azurerm_user_assigned_identity" "app" {
  name                = "id-${var.prefix}-app"
  resource_group_name = data.azurerm_resource_group.rg.name
}

data "azurerm_mssql_server" "sql" {
  name                = "sql-${var.prefix}"
  resource_group_name = data.azurerm_resource_group.rg.name
}

data "azurerm_log_analytics_workspace" "logs" {
  name                = "log-${var.prefix}"
  resource_group_name = data.azurerm_resource_group.rg.name
}

# Project 3's network
data "azurerm_virtual_network" "dev" {
  name                = "vnet-${var.p3_prefix}-dev"
  resource_group_name = "rg-${var.p3_prefix}"
}

data "azurerm_subnet" "data" {
  name                 = "snet-data"
  virtual_network_name = data.azurerm_virtual_network.dev.name
  resource_group_name  = data.azurerm_virtual_network.dev.resource_group_name
}

data "azurerm_network_security_group" "data" {
  name                = "nsg-${var.p3_prefix}-dev-data"
  resource_group_name = data.azurerm_virtual_network.dev.resource_group_name
}

locals {
  rg       = data.azurerm_resource_group.rg.name
  location = var.location
  tags = {
    project    = "inquiry-manager-aks"
    managed-by = "terraform"
  }
}
