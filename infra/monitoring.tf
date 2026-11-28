resource "azurerm_log_analytics_workspace" "logs" {
  name                = "log-${var.prefix}"
  resource_group_name = local.rg
  location            = local.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  daily_quota_gb      = 0.2
  tags                = local.tags
}

resource "azurerm_application_insights" "app" {
  name                = "appi-${var.prefix}"
  resource_group_name = local.rg
  location            = local.location
  workspace_id        = azurerm_log_analytics_workspace.logs.id
  application_type    = "web"
  tags                = local.tags
}

resource "azurerm_monitor_action_group" "staff" {
  name                = "ag-${var.prefix}-staff"
  resource_group_name = local.rg
  short_name          = "staff"
  tags                = local.tags

  email_receiver {
    name          = "staff"
    email_address = var.staff_email
  }
}

# A VM failing its health probe: the load balancer has already stopped sending it traffic.
resource "azurerm_monitor_metric_alert" "unhealthy_vm" {
  count               = var.enable_compute ? 1 : 0
  name                = "alert-${var.prefix}-unhealthy-vm"
  resource_group_name = local.rg
  scopes              = [azurerm_lb.web[0].id]
  description         = "At least one VM is failing the load balancer health probe"
  severity            = 2
  frequency           = "PT1M"
  window_size         = "PT5M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.Network/loadBalancers"
    metric_name      = "DipAvailability"
    aggregation      = "Average"
    operator         = "LessThan"
    threshold        = 100
  }

  action {
    action_group_id = azurerm_monitor_action_group.staff.id
  }
}

# Enquiries piling up on the queue: the workers have stopped or can't keep up.
resource "azurerm_monitor_metric_alert" "queue_backlog" {
  name                = "alert-${var.prefix}-queue-backlog"
  resource_group_name = local.rg
  scopes              = ["${azapi_resource.storage.id}/queueServices/default"]
  description         = "More than 20 enquiries are waiting to be processed"
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.Storage/storageAccounts/queueServices"
    metric_name      = "QueueMessageCount"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 20
  }

  action {
    action_group_id = azurerm_monitor_action_group.staff.id
  }
}
