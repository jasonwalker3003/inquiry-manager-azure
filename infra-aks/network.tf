# A subnet for the AKS nodes in Project 3's dev spoke. Pods get addresses from a separate overlay
# range (192.168.0.0/16), so they don't use up the VNet's addresses.
resource "azurerm_subnet" "aks" {
  name                            = "snet-aks"
  resource_group_name             = data.azurerm_virtual_network.dev.resource_group_name
  virtual_network_name            = data.azurerm_virtual_network.dev.name
  address_prefixes                = [var.aks_subnet_cidr]
  default_outbound_access_enabled = false # outbound goes through the cluster's own load balancer
}

# Project 3's data subnet only accepted the app subnet. The pods reach SQL and Storage through
# Project 4's private endpoints there, from the node addresses in snet-aks.
resource "azurerm_network_security_rule" "data_from_aks" {
  name                        = "data-allow-aks"
  priority                    = 110
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_ranges     = ["443", "1433"]
  source_address_prefix       = var.aks_subnet_cidr
  destination_address_prefix  = data.azurerm_subnet.data.address_prefixes[0]
  resource_group_name         = data.azurerm_network_security_group.data.resource_group_name
  network_security_group_name = data.azurerm_network_security_group.data.name
}
