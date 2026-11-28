# Everything here is behind the lab switch: it's the part billed by the hour.
locals {
  compute = var.enable_compute ? 1 : 0

  # Settings each VM's containers receive. No secrets: identity does the signing in.
  app_env = {
    AZURE_CLIENT_ID                       = azurerm_user_assigned_identity.app.client_id
    SQL_SERVER                            = azurerm_mssql_server.sql.fully_qualified_domain_name
    SQL_DATABASE                          = azapi_resource.db.name
    BLOB_ACCOUNT_URL                      = "https://${azapi_resource.storage.name}.blob.core.windows.net"
    QUEUE_ACCOUNT_URL                     = "https://${azapi_resource.storage.name}.queue.core.windows.net"
    OPENAI_ENDPOINT                       = azurerm_cognitive_account.openai.endpoint
    OPENAI_CHAT_DEPLOYMENT                = azurerm_cognitive_deployment.chat.name
    OPENAI_EMBED_DEPLOYMENT               = azurerm_cognitive_deployment.embed.name
    SEARCH_ENDPOINT                       = "https://${azurerm_search_service.search.name}.search.windows.net"
    SEARCH_INDEX                          = "faq"
    ACS_ENDPOINT                          = "https://${azurerm_communication_service.acs.hostname}"
    EMAIL_SENDER                          = "DoNotReply@${azurerm_email_communication_service_domain.azure.from_sender_domain}"
    STAFF_EMAIL                           = var.staff_email
    KEY_VAULT_URL                         = azurerm_key_vault.app.vault_uri
    APPLICATIONINSIGHTS_CONNECTION_STRING = azurerm_application_insights.app.connection_string
  }
}

resource "azurerm_public_ip" "lb" {
  count               = local.compute
  name                = "pip-${var.prefix}-lb"
  resource_group_name = local.rg
  location            = local.location
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"] # zone-redundant: survives a zone failure
  tags                = local.tags
}

resource "azurerm_lb" "web" {
  count               = local.compute
  name                = "lb-${var.prefix}"
  resource_group_name = local.rg
  location            = local.location
  sku                 = "Standard"
  tags                = local.tags

  frontend_ip_configuration {
    name                 = "public"
    public_ip_address_id = azurerm_public_ip.lb[0].id
  }
}

resource "azurerm_lb_backend_address_pool" "app" {
  count           = local.compute
  name            = "app"
  loadbalancer_id = azurerm_lb.web[0].id
}

resource "azurerm_lb_probe" "healthz" {
  count               = local.compute
  name                = "healthz"
  loadbalancer_id     = azurerm_lb.web[0].id
  protocol            = "Http"
  port                = 80
  request_path        = "/healthz"
  interval_in_seconds = 5
  number_of_probes    = 2
}

resource "azurerm_lb_rule" "http" {
  count                          = local.compute
  name                           = "http"
  loadbalancer_id                = azurerm_lb.web[0].id
  protocol                       = "Tcp"
  frontend_port                  = 80
  backend_port                   = 80
  frontend_ip_configuration_name = "public"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.app[0].id]
  probe_id                       = azurerm_lb_probe.healthz[0].id
  disable_outbound_snat          = true # outbound is handled by the explicit rule below
}

# The subnets are private (no default internet access), so the VMs reach GitHub's image registry,
# Azure OpenAI and Email through the load balancer's public IP. One known outbound address.
resource "azurerm_lb_outbound_rule" "internet" {
  count                   = local.compute
  name                    = "outbound"
  loadbalancer_id         = azurerm_lb.web[0].id
  protocol                = "All"
  backend_address_pool_id = azurerm_lb_backend_address_pool.app[0].id

  frontend_ip_configuration {
    name = "public"
  }
}

resource "azurerm_orchestrated_virtual_machine_scale_set" "app" {
  count                       = local.compute
  name                        = "vmss-${var.prefix}"
  resource_group_name         = local.rg
  location                    = local.location
  sku_name                    = var.vm_size
  instances                   = 2
  platform_fault_domain_count = 1
  zones                       = ["1", "2", "3"] # VMs are spread across the three zones
  tags                        = local.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  os_profile {
    custom_data = base64encode(templatefile("${path.module}/cloud-init.yaml.tftpl", {
      image   = var.image
      app_env = local.app_env
    }))

    linux_configuration {
      admin_username                  = "azureuser"
      disable_password_authentication = true
      admin_ssh_key {
        username   = "azureuser"
        public_key = file("${path.module}/keys/p4lab.pub")
      }
    }
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  os_disk {
    storage_account_type = "Standard_LRS"
    caching              = "ReadWrite"
  }

  network_interface {
    name    = "nic"
    primary = true
    ip_configuration {
      name                                   = "ipconfig"
      primary                                = true
      subnet_id                              = data.azurerm_subnet.app.id
      load_balancer_backend_address_pool_ids = [azurerm_lb_backend_address_pool.app[0].id]
    }
  }

  boot_diagnostics {}

  lifecycle {
    ignore_changes = [instances] # autoscale owns the count after creation
  }

  # The VMs need outbound internet, their firewall rule, private endpoints and permissions on first boot
  depends_on = [
    azurerm_lb_rule.http,
    azurerm_lb_outbound_rule.internet,
    azurerm_network_security_rule.app_http_internet,
    azurerm_private_endpoint.pe,
    azurerm_private_dns_zone_virtual_network_link.dev,
    azurerm_role_assignment.data,
  ]
}

resource "azurerm_monitor_autoscale_setting" "app" {
  count               = local.compute
  name                = "autoscale-${var.prefix}"
  resource_group_name = local.rg
  location            = local.location
  target_resource_id  = azurerm_orchestrated_virtual_machine_scale_set.app[0].id
  tags                = local.tags

  profile {
    name = "default"
    capacity {
      default = 2
      minimum = 2
      maximum = 4
    }

    rule {
      metric_trigger {
        metric_name        = "Percentage CPU"
        metric_resource_id = azurerm_orchestrated_virtual_machine_scale_set.app[0].id
        time_grain         = "PT1M"
        statistic          = "Average"
        time_window        = "PT5M"
        time_aggregation   = "Average"
        operator           = "GreaterThan"
        threshold          = 60
      }
      scale_action {
        direction = "Increase"
        type      = "ChangeCount"
        value     = "1"
        cooldown  = "PT5M"
      }
    }

    rule {
      metric_trigger {
        metric_name        = "Percentage CPU"
        metric_resource_id = azurerm_orchestrated_virtual_machine_scale_set.app[0].id
        time_grain         = "PT1M"
        statistic          = "Average"
        time_window        = "PT10M"
        time_aggregation   = "Average"
        operator           = "LessThan"
        threshold          = 25
      }
      scale_action {
        direction = "Decrease"
        type      = "ChangeCount"
        value     = "1"
        cooldown  = "PT10M"
      }
    }
  }

  notification {
    email {
      custom_emails = [var.staff_email]
    }
  }
}
