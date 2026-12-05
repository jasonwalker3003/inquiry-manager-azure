# The cluster's own identity. It needs to manage load balancers in the node subnet.
resource "azurerm_user_assigned_identity" "aks" {
  name                = "id-${var.prefix}-aks"
  resource_group_name = local.rg
  location            = local.location
  tags                = local.tags
}

resource "azurerm_role_assignment" "aks_subnet" {
  scope                = azurerm_subnet.aks.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

# Private image registry. Nodes pull with their managed identity (AcrPull), not a password.
resource "azurerm_container_registry" "acr" {
  name                = "acr${var.prefix}"
  resource_group_name = local.rg
  location            = local.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.tags
}

resource "azurerm_kubernetes_cluster" "aks" {
  name                = "aks-${var.prefix}"
  resource_group_name = local.rg
  location            = local.location
  dns_prefix          = "aks-${var.prefix}"
  sku_tier            = "Free" # no control-plane charge and no uptime SLA
  tags                = local.tags

  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"

  # Pods sign in to Azure with workload identity (no secrets in the cluster)
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  # People and pipelines sign in with Entra ID; Azure roles decide what they can do
  local_account_disabled            = true
  role_based_access_control_enabled = true
  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = data.azurerm_client_config.current.tenant_id
  }

  default_node_pool {
    name                        = "system"
    vm_size                     = var.node_vm_size
    vnet_subnet_id              = azurerm_subnet.aks.id
    auto_scaling_enabled        = true
    min_count                   = var.node_min_count
    max_count                   = var.node_max_count
    os_disk_size_gb             = 64
    max_pods                    = 110
    temporary_name_for_rotation = "systemtmp"
    upgrade_settings {
      max_surge = "1"
    }
    tags = local.tags
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    pod_cidr            = "192.168.0.0/16"
    service_cidr        = "172.16.0.0/16"
    dns_service_ip      = "172.16.0.10"
    load_balancer_sku   = "standard"
    outbound_type       = "loadBalancer"
  }

  # Container Insights into Project 4's Log Analytics workspace (its 0.2 GB daily cap applies)
  oms_agent {
    log_analytics_workspace_id      = data.azurerm_log_analytics_workspace.logs.id
    msi_auth_for_monitoring_enabled = true
  }

  lifecycle {
    ignore_changes = [default_node_pool[0].node_count] # the cluster autoscaler owns this
  }

  depends_on = [azurerm_role_assignment.aks_subnet]
}

resource "azurerm_role_assignment" "kubelet_acr_pull" {
  scope                            = azurerm_container_registry.acr.id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.aks.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "me_cluster_admin" {
  scope                = azurerm_kubernetes_cluster.aks.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = var.admin_object_id
}
