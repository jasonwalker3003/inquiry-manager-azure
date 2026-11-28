# Attachments (Blob) and the work queue (Queue) for the worker.
# Zone-redundant (ZRS): three copies across three zones, so a zone failure loses nothing.
# No public network access and no account keys: only the app's identity, over a private endpoint.
#
# Created with azapi because azurerm also reads the account's data plane (blob and queue settings),
# which fails from GitHub's runners once public access is off. azapi only uses the management API.
resource "azapi_resource" "storage" {
  type      = "Microsoft.Storage/storageAccounts@2023-05-01"
  name      = "st${var.prefix}app"
  parent_id = data.azurerm_resource_group.rg.id
  location  = local.location
  tags      = local.tags
  body = {
    kind = "StorageV2"
    sku  = { name = "Standard_ZRS" }
    properties = {
      accessTier                   = "Hot"
      minimumTlsVersion            = "TLS1_2"
      supportsHttpsTrafficOnly     = true
      allowBlobPublicAccess        = false
      allowSharedKeyAccess         = false
      defaultToOAuthAuthentication = true
      publicNetworkAccess          = "Disabled"
    }
  }
}
