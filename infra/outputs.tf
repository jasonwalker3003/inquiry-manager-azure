output "app_url" {
  value = var.enable_compute ? "http://${azurerm_public_ip.lb[0].ip_address}" : "(compute is switched off)"
}

output "vmss_name" {
  value = "vmss-${var.prefix}"
}

output "openai_endpoint" {
  value = azurerm_cognitive_account.openai.endpoint
}

output "search_endpoint" {
  value = "https://${azurerm_search_service.search.name}.search.windows.net"
}

output "key_vault_name" {
  value = azurerm_key_vault.app.name
}

output "sql_server" {
  value = azurerm_mssql_server.sql.fully_qualified_domain_name
}

output "storage_account" {
  value = azapi_resource.storage.name
}

output "identity_client_id" {
  value = azurerm_user_assigned_identity.app.client_id
}

# Every setting the app needs, for Project 5's Helm deploys (sensitive: includes the staff email)
output "app_env" {
  value     = local.app_env
  sensitive = true
}
