resource "azurerm_storage_account" "this" {
  #checkov:skip=CKV_AZURE_59:Public access is off unless the caller lists allowed_ip_ranges, and the firewall then denies everyone else
  #checkov:skip=CKV_AZURE_190:Anonymous access to containers is off (allow_nested_items_to_be_public)
  #checkov:skip=CKV_AZURE_206:The caller chooses the replication. The default, ZRS, survives losing a zone
  #checkov:skip=CKV_AZURE_33:Queues aren't supported. This module is for blobs
  #checkov:skip=CKV2_AZURE_1:Microsoft's keys encrypt the data. A customer-managed key needs a vault that outlives the account
  #checkov:skip=CKV2_AZURE_33:The private endpoint is optional, because some callers have no virtual network
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = var.replication_type

  # Entra roles are the only way in: no account keys, no SAS tokens made from them, no local users and
  # no anonymous access
  shared_access_key_enabled       = false
  default_to_oauth_authentication = true
  local_user_enabled              = false
  allow_nested_items_to_be_public = false

  min_tls_version                  = "TLS1_2"
  https_traffic_only_enabled       = true
  cross_tenant_replication_enabled = false

  # Public access is only on when someone is allowed to use it
  public_network_access = length(var.allowed_ip_ranges) > 0 ? "Enabled" : "Disabled"

  network_rules {
    default_action = "Deny"
    bypass         = ["AzureServices"]
    ip_rules       = var.allowed_ip_ranges
  }

  # This also keeps what a blob held before it was overwritten
  blob_properties {
    delete_retention_policy {
      days = var.soft_delete_retention_days
    }
    container_delete_retention_policy {
      days = var.soft_delete_retention_days
    }
  }
}

# Made through Azure's management API, so Terraform doesn't need to reach the account's own address
resource "azurerm_storage_container" "this" {
  #checkov:skip=CKV2_AZURE_21:Reads are logged by the diagnostic setting, when the caller gives a workspace
  for_each = var.containers

  name                  = each.value
  storage_account_id    = azurerm_storage_account.this.id
  container_access_type = "private"
}

resource "azurerm_role_assignment" "this" {
  for_each = var.role_assignments

  scope                = azurerm_storage_account.this.id
  role_definition_name = each.value.role
  principal_id         = each.value.principal_id
  principal_type       = each.value.principal_type
}

resource "azurerm_private_endpoint" "this" {
  count = var.private_endpoint == null ? 0 : 1

  name                = var.private_endpoint.name
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.private_endpoint.subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = var.private_endpoint.name
    private_connection_resource_id = azurerm_storage_account.this.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  dynamic "ip_configuration" {
    for_each = var.private_endpoint.private_ip_address == null ? [] : [var.private_endpoint.private_ip_address]

    content {
      name               = "default"
      private_ip_address = ip_configuration.value
      subresource_name   = "blob"
      member_name        = "blob"
    }
  }

  dynamic "private_dns_zone_group" {
    for_each = length(var.private_endpoint.private_dns_zone_ids) > 0 ? [1] : []

    content {
      name                 = "default"
      private_dns_zone_ids = var.private_endpoint.private_dns_zone_ids
    }
  }
}

# Logs belong to the blob service, not to the account itself
resource "azurerm_monitor_diagnostic_setting" "this" {
  count = var.diagnostic_settings == null ? 0 : 1

  name                       = var.diagnostic_settings.name
  target_resource_id         = "${azurerm_storage_account.this.id}/blobServices/default"
  log_analytics_workspace_id = var.diagnostic_settings.log_analytics_workspace_id

  dynamic "enabled_log" {
    for_each = toset(["StorageRead", "StorageWrite", "StorageDelete"])

    content {
      category = enabled_log.value
    }
  }
}
