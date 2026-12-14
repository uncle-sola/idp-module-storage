output "id" {
  description = "Resource ID of the storage account."
  value       = azurerm_storage_account.this.id
}

output "name" {
  description = "Name of the storage account."
  value       = azurerm_storage_account.this.name
}

output "blob_endpoint" {
  description = "Address applications use to reach the blobs, e.g. https://example.blob.core.windows.net/."
  value       = azurerm_storage_account.this.primary_blob_endpoint
}

output "private_ip_address" {
  description = "Private endpoint's IP address, or null if there is no private endpoint."
  value       = one(azurerm_private_endpoint.this[*].private_service_connection[0].private_ip_address)
}
