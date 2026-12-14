# ---------- Required ----------

variable "name" {
  description = "Name of the storage account. Names are unique across the whole of Azure."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{3,24}$", var.name))
    error_message = "name must be 3-24 lower-case letters and digits."
  }
}

variable "resource_group_name" {
  description = "Name of the existing resource group to create the account in."
  type        = string
  nullable    = false
}

variable "location" {
  description = "Azure region, e.g. uksouth."
  type        = string
  nullable    = false
}

# ---------- Storage settings ----------

variable "replication_type" {
  description = "Where the copies are kept: LRS (one data centre), ZRS (three zones in the region), GRS or GZRS (a second region too), or RAGRS or RAGZRS (which can be read there)."
  type        = string
  default     = "ZRS"

  validation {
    condition     = contains(["LRS", "ZRS", "GRS", "GZRS", "RAGRS", "RAGZRS"], var.replication_type)
    error_message = "replication_type must be LRS, ZRS, GRS, GZRS, RAGRS or RAGZRS."
  }
}

variable "soft_delete_retention_days" {
  description = "Days that deleted or overwritten blobs, and deleted containers, can be recovered for (1-365). It doesn't protect against deleting the account itself."
  type        = number
  default     = 30

  validation {
    condition     = var.soft_delete_retention_days >= 1 && var.soft_delete_retention_days <= 365 && floor(var.soft_delete_retention_days) == var.soft_delete_retention_days
    error_message = "soft_delete_retention_days must be a whole number from 1 to 365."
  }
}

variable "containers" {
  description = "Names of private containers to create. Removing one deletes it and its blobs."
  type        = set(string)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for name in var.containers : can(regex("^[a-z0-9](-?[a-z0-9])+$", name)) && length(name) >= 3 && length(name) <= 63])
    error_message = "Each container name must be 3-63 characters: lower-case letters, digits and single hyphens, starting and ending with a letter or digit."
  }
}

variable "tags" {
  description = "Tags for every resource the module creates."
  type        = map(string)
  default     = {}
}

# ---------- Network ----------

variable "allowed_ip_ranges" {
  description = "Public IPv4 addresses or CIDR ranges that can reach the blobs. Public access is off completely when this is empty."
  type        = set(string)
  default     = []
  nullable    = false

  validation {
    condition = alltrue([
      for range in var.allowed_ip_ranges :
      can(cidrhost(strcontains(range, "/") ? range : "${range}/32", 0)) && !strcontains(range, ":")
    ])
    error_message = "Each entry in allowed_ip_ranges must be an IPv4 address or CIDR range, e.g. 203.0.113.10 or 203.0.113.0/24."
  }

  validation {
    condition = alltrue([
      for range in var.allowed_ip_ranges :
      !can(regex("^(0\\.|10\\.|127\\.|169\\.254\\.|192\\.168\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.)", range)) && !can(regex("/[0-7]$", range))
    ])
    error_message = "allowed_ip_ranges takes public addresses only, in ranges no wider than /8. Use private_endpoint for private networks."
  }

  # Azure refuses these
  validation {
    condition     = alltrue([for range in var.allowed_ip_ranges : !can(regex("/3[12]$", range))])
    error_message = "Storage firewalls don't take /31 or /32 ranges. List the addresses one by one, without a prefix."
  }
}

variable "private_endpoint" {
  description = <<-EOT
    Private endpoint for the blobs, or null for none.

    - `name` - name of the private endpoint.
    - `subnet_id` - subnet to create it in.
    - `private_dns_zone_ids` - privatelink.blob.core.windows.net zones to register its address in.
    - `private_ip_address` - fixed address in the subnet, or null to let Azure choose. Changing it recreates the endpoint, not the account. If any endpoint in a subnet has a fixed address, give them all one, so that Azure can't choose an address you have reserved.
  EOT
  type = object({
    name                 = string
    subnet_id            = string
    private_dns_zone_ids = optional(list(string), [])
    private_ip_address   = optional(string)
  })
  default = null

  validation {
    condition     = try(var.private_endpoint.private_ip_address, null) == null || can(cidrnetmask("${var.private_endpoint.private_ip_address}/32"))
    error_message = "private_endpoint.private_ip_address must be an IPv4 address, e.g. 10.0.1.4."
  }
}

# ---------- Access ----------

variable "role_assignments" {
  description = <<-EOT
    Who can use the blobs. The map key is a name you choose and must not change later, because it identifies the assignment.

    - `role` - Storage Blob Data Reader or Storage Blob Data Contributor.
    - `principal_id` - object ID of the user, group or service principal in Entra ID.
    - `principal_type` - User, Group or ServicePrincipal.
  EOT
  type = map(object({
    role           = string
    principal_id   = string
    principal_type = string
  }))
  default  = {}
  nullable = false

  # Storage Blob Data Owner is left out on purpose: the roles here are enough to use the blobs
  validation {
    condition     = alltrue([for assignment in values(var.role_assignments) : contains(["Storage Blob Data Reader", "Storage Blob Data Contributor"], assignment.role)])
    error_message = "role must be Storage Blob Data Reader or Storage Blob Data Contributor."
  }

  validation {
    condition = alltrue([
      for assignment in values(var.role_assignments) :
      can(regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$", assignment.principal_id))
    ])
    error_message = "principal_id must be an Entra object ID (a GUID)."
  }

  validation {
    condition     = alltrue([for assignment in values(var.role_assignments) : contains(["User", "Group", "ServicePrincipal"], assignment.principal_type)])
    error_message = "principal_type must be User, Group or ServicePrincipal."
  }
}

# ---------- Logging ----------

variable "diagnostic_settings" {
  description = <<-EOT
    Where to send a log of every read, write and delete, or null for nowhere.

    - `name` - name of the diagnostic setting.
    - `log_analytics_workspace_id` - workspace to send them to.
  EOT
  type = object({
    name                       = string
    log_analytics_workspace_id = string
  })
  default = null
}
