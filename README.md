# idp-module-storage

A reusable Terraform module that creates an Azure storage account for blobs, with secure defaults. It
is part of the IDP self-service platform, and works on its own too.

It creates the account and, if you ask for them, containers, a private endpoint, role assignments and
access logging. It doesn't cover file shares, queues or tables.

## Defaults

| Setting | Default | Can you change it? |
|---|---|---|
| Sign-in | Entra roles only. Account keys, local users and anonymous access are off | No |
| Public network access | Off | Yes: list the public addresses to allow in `allowed_ip_ranges` |
| Firewall | Denies everyone not listed | No |
| Encryption in transit | HTTPS with TLS 1.2 or later | No |
| Copies | Three zones in the region (ZRS) | Yes, with `replication_type` |
| Soft delete | 30 days, for deleted or overwritten blobs and deleted containers | Yes, 1-365 days |

The firewall lets trusted Microsoft services through (`bypass = ["AzureServices"]`). They still need a
role on the account.

## Usage

```hcl
provider "azurerm" {
  storage_use_azuread = true # There are no account keys to sign in with

  features {
    storage {
      data_plane_available = false # So Terraform doesn't have to reach the account itself
    }
  }
}

module "storage" {
  source = "git::https://github.com/uncle-sola/idp-module-storage.git?ref=v1.0.0"

  name                = "devidpuksstpayments"
  resource_group_name = "dev-idp-uks-rg-payments"
  location            = "uksouth"
  containers          = ["invoices"]

  private_endpoint = {
    name                 = "dev-idp-uks-pep-payments-st"
    subnet_id            = var.subnet_id
    private_dns_zone_ids = [var.blob_dns_zone_id]
  }

  role_assignments = {
    payments_team = {
      role           = "Storage Blob Data Contributor"
      principal_id   = var.payments_group_object_id
      principal_type = "Group"
    }
  }
}
```

Pin `ref` to a release. See [examples/default](examples/default) for the smallest configuration and
[examples/complete](examples/complete) for every feature.

### Good to know

- **Deleting the account deletes its data.** Soft delete covers blobs and containers, not the account.
  Azure support can sometimes restore a recently deleted account, but don't rely on it.
- **The provider settings matter.** Without `data_plane_available = false`, Terraform tries to reach
  the account's own address. It hangs or fails where that address is private.
- **Permissions:** whoever runs Terraform needs to create storage accounts in the resource group, and
  to assign roles if you use `role_assignments`. Creating an account doesn't give them access to its
  blobs.
- **Connecting privately:** use the account's normal address (`blob_endpoint`). It resolves to the
  private endpoint wherever the `privatelink.blob.core.windows.net` zone is linked.
- **Tools must sign in with Entra.** With the Azure CLI, add `--auth-mode login`. Connection strings
  and tokens made from account keys don't work.
- **Names are global:** a plan can't tell that someone else is using a name. The apply fails if so.

## Running it locally

`scripts/tf.sh` runs the examples and tests with your own `az login`:

```bash
./scripts/tf.sh validate                  # formatting, the module and both examples
./scripts/tf.sh test                      # plan tests, no Azure needed
EXAMPLE=complete ./scripts/tf.sh plan     # plan an example
EXAMPLE=complete ./scripts/tf.sh apply    # shows the saved plan and asks first
EXAMPLE=complete ./scripts/tf.sh destroy-non-protected   # keep the account, destroy the rest
EXAMPLE=complete ./scripts/tf.sh destroy                 # destroy everything, data included
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to change the module and how releases work.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.12.0, < 6.0.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.12.0, < 6.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [azurerm_monitor_diagnostic_setting.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/monitor_diagnostic_setting) | resource |
| [azurerm_private_endpoint.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/private_endpoint) | resource |
| [azurerm_role_assignment.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_storage_account.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account) | resource |
| [azurerm_storage_container.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_container) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_location"></a> [location](#input\_location) | Azure region, e.g. uksouth. | `string` | n/a | yes |
| <a name="input_name"></a> [name](#input\_name) | Name of the storage account. Names are unique across the whole of Azure. | `string` | n/a | yes |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | Name of the existing resource group to create the account in. | `string` | n/a | yes |
| <a name="input_allowed_ip_ranges"></a> [allowed\_ip\_ranges](#input\_allowed\_ip\_ranges) | Public IPv4 addresses or CIDR ranges that can reach the blobs. Public access is off completely when this is empty. | `set(string)` | `[]` | no |
| <a name="input_containers"></a> [containers](#input\_containers) | Names of private containers to create. Removing one deletes it and its blobs. | `set(string)` | `[]` | no |
| <a name="input_diagnostic_settings"></a> [diagnostic\_settings](#input\_diagnostic\_settings) | Where to send a log of every read, write and delete, or null for nowhere.<br/><br/>- `name` - name of the diagnostic setting.<br/>- `log_analytics_workspace_id` - workspace to send them to. | <pre>object({<br/>    name                       = string<br/>    log_analytics_workspace_id = string<br/>  })</pre> | `null` | no |
| <a name="input_private_endpoint"></a> [private\_endpoint](#input\_private\_endpoint) | Private endpoint for the blobs, or null for none.<br/><br/>- `name` - name of the private endpoint.<br/>- `subnet_id` - subnet to create it in.<br/>- `private_dns_zone_ids` - privatelink.blob.core.windows.net zones to register its address in.<br/>- `private_ip_address` - fixed address in the subnet, or null to let Azure choose. Changing it recreates the endpoint, not the account. If any endpoint in a subnet has a fixed address, give them all one, so that Azure can't choose an address you have reserved. | <pre>object({<br/>    name                 = string<br/>    subnet_id            = string<br/>    private_dns_zone_ids = optional(list(string), [])<br/>    private_ip_address   = optional(string)<br/>  })</pre> | `null` | no |
| <a name="input_replication_type"></a> [replication\_type](#input\_replication\_type) | Where the copies are kept: LRS (one data centre), ZRS (three zones in the region), GRS or GZRS (a second region too), or RAGRS or RAGZRS (which can be read there). | `string` | `"ZRS"` | no |
| <a name="input_role_assignments"></a> [role\_assignments](#input\_role\_assignments) | Who can use the blobs. The map key is a name you choose and must not change later, because it identifies the assignment.<br/><br/>- `role` - Storage Blob Data Reader or Storage Blob Data Contributor.<br/>- `principal_id` - object ID of the user, group or service principal in Entra ID.<br/>- `principal_type` - User, Group or ServicePrincipal. | <pre>map(object({<br/>    role           = string<br/>    principal_id   = string<br/>    principal_type = string<br/>  }))</pre> | `{}` | no |
| <a name="input_soft_delete_retention_days"></a> [soft\_delete\_retention\_days](#input\_soft\_delete\_retention\_days) | Days that deleted or overwritten blobs, and deleted containers, can be recovered for (1-365). It doesn't protect against deleting the account itself. | `number` | `30` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags for every resource the module creates. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_blob_endpoint"></a> [blob\_endpoint](#output\_blob\_endpoint) | Address applications use to reach the blobs, e.g. https://example.blob.core.windows.net/. |
| <a name="output_id"></a> [id](#output\_id) | Resource ID of the storage account. |
| <a name="output_name"></a> [name](#output\_name) | Name of the storage account. |
| <a name="output_private_ip_address"></a> [private\_ip\_address](#output\_private\_ip\_address) | Private endpoint's IP address, or null if there is no private endpoint. |
<!-- END_TF_DOCS -->
