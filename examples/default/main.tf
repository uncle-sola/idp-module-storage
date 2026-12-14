# The smallest configuration: no public access and no private endpoint, so nothing can reach the blobs
# until you add one or the other.

terraform {
  required_version = ">= 1.9.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.12.0, < 6.0.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  # There are no account keys to sign in with
  storage_use_azuread = true

  features {
    storage {
      data_plane_available = false # Terraform manages everything without reaching the account itself
    }
  }
}

# Storage account names are unique across Azure
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_resource_group" "example" {
  name     = "rg-storage-default-${random_string.suffix.result}"
  location = "uksouth"
}

module "storage" {
  source = "../../"

  name                = "stdefault${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.example.name
  location            = azurerm_resource_group.example.location
}

output "blob_endpoint" {
  description = "Address of the example account's blobs."
  value       = module.storage.blob_endpoint
}
