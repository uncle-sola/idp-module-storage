# Plan tests: what the module would create, and which inputs it refuses. The provider is mocked, so
# they need no Azure access and create nothing.

mock_provider "azurerm" {}

variables {
  name                = "stplantest"
  resource_group_name = "rg-plan-test"
  location            = "uksouth"
}

# ---------- Defaults ----------

run "defaults_are_secure" {
  command = plan

  assert {
    condition = (
      !azurerm_storage_account.this.shared_access_key_enabled &&
      !azurerm_storage_account.this.local_user_enabled &&
      !azurerm_storage_account.this.allow_nested_items_to_be_public &&
      azurerm_storage_account.this.default_to_oauth_authentication
    )
    error_message = "Entra roles must be the only way in."
  }
  assert {
    condition     = azurerm_storage_account.this.public_network_access == "Disabled"
    error_message = "Public access must be off by default."
  }
  assert {
    condition     = azurerm_storage_account.this.network_rules[0].default_action == "Deny"
    error_message = "The firewall must deny by default."
  }
  assert {
    condition     = azurerm_storage_account.this.min_tls_version == "TLS1_2" && azurerm_storage_account.this.https_traffic_only_enabled
    error_message = "Connections must be encrypted, with TLS 1.2 or later."
  }
  assert {
    condition     = !azurerm_storage_account.this.cross_tenant_replication_enabled
    error_message = "Data must not be copied to another tenant."
  }
  assert {
    condition = (
      azurerm_storage_account.this.blob_properties[0].delete_retention_policy[0].days == 30 &&
      azurerm_storage_account.this.blob_properties[0].container_delete_retention_policy[0].days == 30
    )
    error_message = "Deleted blobs and containers must be kept for 30 days by default."
  }
  assert {
    condition     = azurerm_storage_account.this.account_replication_type == "ZRS"
    error_message = "The default must survive losing a zone."
  }
}

run "defaults_create_only_the_account" {
  command = plan

  assert {
    condition     = length(azurerm_storage_container.this) == 0 && length(azurerm_private_endpoint.this) == 0 && length(azurerm_role_assignment.this) == 0 && length(azurerm_monitor_diagnostic_setting.this) == 0
    error_message = "The containers, private endpoint, role assignments and diagnostic setting must be optional."
  }
  assert {
    condition     = output.private_ip_address == null
    error_message = "private_ip_address must be null without a private endpoint."
  }
}

# ---------- Overrides ----------

run "settings_can_be_overridden" {
  command = plan

  variables {
    replication_type           = "LRS"
    soft_delete_retention_days = 7
    tags                       = { team = "payments" }
  }

  assert {
    condition = (
      azurerm_storage_account.this.account_replication_type == "LRS" &&
      azurerm_storage_account.this.blob_properties[0].delete_retention_policy[0].days == 7 &&
      azurerm_storage_account.this.tags["team"] == "payments"
    )
    error_message = "The replication, retention and tags must come from the inputs."
  }
}

run "containers_are_private" {
  command = plan

  variables {
    containers = ["invoices", "raw-data"]
  }

  assert {
    condition     = toset(keys(azurerm_storage_container.this)) == toset(["invoices", "raw-data"]) && alltrue([for container in azurerm_storage_container.this : container.container_access_type == "private"])
    error_message = "Each container must be created, with no anonymous access."
  }
}

run "allowed_ips_open_the_firewall_only_to_them" {
  command = plan

  variables {
    allowed_ip_ranges = ["203.0.113.10", "198.51.100.0/24"]
  }

  assert {
    condition     = azurerm_storage_account.this.public_network_access == "Enabled"
    error_message = "Public access must be on when there are allowed IPs."
  }
  assert {
    condition     = azurerm_storage_account.this.network_rules[0].default_action == "Deny"
    error_message = "The firewall must still deny everyone else."
  }
  assert {
    condition     = azurerm_storage_account.this.network_rules[0].ip_rules == toset(["203.0.113.10", "198.51.100.0/24"])
    error_message = "The firewall must allow exactly the listed ranges."
  }
}

run "private_endpoint_is_created" {
  command = plan

  variables {
    private_endpoint = {
      name                 = "pep-plan-test"
      subnet_id            = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_dns_zone_ids = ["/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"]
    }
  }

  assert {
    condition     = azurerm_private_endpoint.this[0].private_service_connection[0].subresource_names == tolist(["blob"])
    error_message = "The private endpoint must connect to the blobs."
  }
  assert {
    condition     = length(azurerm_private_endpoint.this[0].private_dns_zone_group) == 1
    error_message = "The private endpoint must register in the DNS zone."
  }
  assert {
    condition     = azurerm_storage_account.this.public_network_access == "Disabled"
    error_message = "A private endpoint must not turn public access on."
  }
}

run "private_endpoint_without_dns" {
  command = plan

  variables {
    private_endpoint = {
      name      = "pep-plan-test"
      subnet_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
    }
  }

  assert {
    condition     = length(azurerm_private_endpoint.this[0].private_dns_zone_group) == 0
    error_message = "There must be no DNS zone group without a zone."
  }
}

run "azure_chooses_the_private_address_by_default" {
  command = plan

  variables {
    private_endpoint = {
      name      = "pep-plan-test"
      subnet_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
    }
  }

  assert {
    condition     = length(azurerm_private_endpoint.this[0].ip_configuration) == 0
    error_message = "Callers who set no address must see no change."
  }
}

run "the_private_address_can_be_fixed" {
  command = plan

  variables {
    private_endpoint = {
      name               = "pep-plan-test"
      subnet_id          = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_ip_address = "10.0.1.4"
    }
  }

  assert {
    condition = (
      one(azurerm_private_endpoint.this[0].ip_configuration).private_ip_address == "10.0.1.4" &&
      one(azurerm_private_endpoint.this[0].ip_configuration).subresource_name == "blob" &&
      one(azurerm_private_endpoint.this[0].ip_configuration).member_name == "blob"
    )
    error_message = "The endpoint must use the address it was given, for the blobs."
  }
}

run "roles_and_logging_are_created" {
  command = plan

  variables {
    role_assignments = {
      owner = {
        role           = "Storage Blob Data Contributor"
        principal_id   = "22222222-2222-2222-2222-222222222222"
        principal_type = "User"
      }
      app = {
        role           = "Storage Blob Data Reader"
        principal_id   = "33333333-3333-3333-3333-333333333333"
        principal_type = "ServicePrincipal"
      }
    }
    diagnostic_settings = {
      name                       = "logs"
      log_analytics_workspace_id = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/law"
    }
  }

  assert {
    condition     = azurerm_role_assignment.this["owner"].role_definition_name == "Storage Blob Data Contributor" && azurerm_role_assignment.this["app"].principal_type == "ServicePrincipal"
    error_message = "Each role assignment must use its own role and principal."
  }
  assert {
    condition     = toset([for log in azurerm_monitor_diagnostic_setting.this[0].enabled_log : log.category]) == toset(["StorageRead", "StorageWrite", "StorageDelete"])
    error_message = "Reads, writes and deletes must all be logged."
  }
}

# ---------- Refused inputs ----------

run "refuses_a_malformed_private_address" {
  command = plan
  variables {
    private_endpoint = {
      name               = "pep-plan-test"
      subnet_id          = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet"
      private_ip_address = "10.0.1.400"
    }
  }
  expect_failures = [var.private_endpoint]
}

run "refuses_a_name_over_24_characters" {
  command = plan
  variables {
    name = "staaaaaaaaaaaaaaaaaaaaaaa"
  }
  expect_failures = [var.name]
}

run "refuses_hyphens_in_the_name" {
  command = plan
  variables {
    name = "st-test"
  }
  expect_failures = [var.name]
}

run "refuses_capitals_in_the_name" {
  command = plan
  variables {
    name = "stTest"
  }
  expect_failures = [var.name]
}

run "refuses_an_unknown_replication_type" {
  command = plan
  variables {
    replication_type = "standard"
  }
  expect_failures = [var.replication_type]
}

run "refuses_no_soft_delete" {
  command = plan
  variables {
    soft_delete_retention_days = 0
  }
  expect_failures = [var.soft_delete_retention_days]
}

run "refuses_retention_over_365_days" {
  command = plan
  variables {
    soft_delete_retention_days = 366
  }
  expect_failures = [var.soft_delete_retention_days]
}

run "refuses_a_bad_container_name" {
  command = plan
  variables {
    containers = ["Raw_Data"]
  }
  expect_failures = [var.containers]
}

run "refuses_double_hyphens_in_a_container_name" {
  command = plan
  variables {
    containers = ["raw--data"]
  }
  expect_failures = [var.containers]
}

run "refuses_a_container_name_that_is_too_short" {
  command = plan
  variables {
    containers = ["ab"]
  }
  expect_failures = [var.containers]
}

run "refuses_a_malformed_ip" {
  command = plan
  variables {
    allowed_ip_ranges = ["203.0.113.300"]
  }
  expect_failures = [var.allowed_ip_ranges]
}

run "refuses_the_whole_internet" {
  command = plan
  variables {
    allowed_ip_ranges = ["0.0.0.0/0"]
  }
  expect_failures = [var.allowed_ip_ranges]
}

run "refuses_a_private_range" {
  command = plan
  variables {
    allowed_ip_ranges = ["10.16.0.0/16"]
  }
  expect_failures = [var.allowed_ip_ranges]
}

run "refuses_a_single_address_written_as_a_range" {
  command = plan
  variables {
    allowed_ip_ranges = ["203.0.113.10/32"]
  }
  expect_failures = [var.allowed_ip_ranges]
}

run "refuses_the_owner_role" {
  command = plan
  variables {
    role_assignments = {
      admin = {
        role           = "Storage Blob Data Owner"
        principal_id   = "22222222-2222-2222-2222-222222222222"
        principal_type = "User"
      }
    }
  }
  expect_failures = [var.role_assignments]
}

run "refuses_a_principal_that_is_not_an_object_id" {
  command = plan
  variables {
    role_assignments = {
      someone = {
        role           = "Storage Blob Data Reader"
        principal_id   = "someone@example.com"
        principal_type = "User"
      }
    }
  }
  expect_failures = [var.role_assignments]
}
