# The app is deployed into Project 3's dev spoke. These look it up by name; Project 3 still owns it.
data "azurerm_virtual_network" "dev" {
  name                = "vnet-${var.p3_prefix}-dev"
  resource_group_name = "rg-${var.p3_prefix}"
}

data "azurerm_subnet" "app" {
  name                 = "snet-app"
  virtual_network_name = data.azurerm_virtual_network.dev.name
  resource_group_name  = data.azurerm_virtual_network.dev.resource_group_name
}

data "azurerm_subnet" "data" {
  name                 = "snet-data"
  virtual_network_name = data.azurerm_virtual_network.dev.name
  resource_group_name  = data.azurerm_virtual_network.dev.resource_group_name
}

data "azurerm_network_security_group" "app" {
  name                = "nsg-${var.p3_prefix}-dev-app"
  resource_group_name = data.azurerm_virtual_network.dev.resource_group_name
}

# Project 3's app tier only accepted 8080 from the web tier. Customers now arrive through a public
# load balancer, which keeps their own IP addresses, so the app subnet must allow port 80 from the internet.
# Added as a separate rule resource: Project 3's Terraform won't remove it (see Project 3, ADR 0005).
resource "azurerm_network_security_rule" "app_http_internet" {
  count                       = var.enable_compute ? 1 : 0
  name                        = "app-allow-http-internet"
  priority                    = 300
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_range      = "80"
  source_address_prefix       = "Internet"
  destination_address_prefix  = data.azurerm_subnet.app.address_prefixes[0]
  resource_group_name         = data.azurerm_network_security_group.app.resource_group_name
  network_security_group_name = data.azurerm_network_security_group.app.name
}

# Private DNS: inside the VNet, the normal service names resolve to the private endpoints' IPs.
locals {
  private_dns = {
    sql   = "privatelink.database.windows.net"
    blob  = "privatelink.blob.core.windows.net"
    queue = "privatelink.queue.core.windows.net"
  }
}

resource "azurerm_private_dns_zone" "zone" {
  for_each            = local.private_dns
  name                = each.value
  resource_group_name = local.rg
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "dev" {
  for_each              = local.private_dns
  name                  = "link-${var.p3_prefix}-dev"
  resource_group_name   = local.rg
  private_dns_zone_name = azurerm_private_dns_zone.zone[each.key].name
  virtual_network_id    = data.azurerm_virtual_network.dev.id
  registration_enabled  = false
}

# Private endpoints in Project 3's data subnet (billed by the hour, so behind a lab switch).
# On with the scale set (enable_compute) or on their own for Project 5's AKS (enable_private_endpoints).
locals {
  endpoints = var.enable_compute || var.enable_private_endpoints ? {
    sql   = { target = azurerm_mssql_server.sql.id, subresource = "sqlServer" }
    blob  = { target = azapi_resource.storage.id, subresource = "blob" }
    queue = { target = azapi_resource.storage.id, subresource = "queue" }
  } : {}
}

resource "azurerm_private_endpoint" "pe" {
  for_each            = local.endpoints
  name                = "pe-${var.prefix}-${each.key}"
  resource_group_name = local.rg
  location            = local.location
  subnet_id           = data.azurerm_subnet.data.id
  tags                = local.tags

  private_service_connection {
    name                           = "psc-${each.key}"
    private_connection_resource_id = each.value.target
    subresource_names              = [each.value.subresource]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [azurerm_private_dns_zone.zone[each.key].id]
  }
}
