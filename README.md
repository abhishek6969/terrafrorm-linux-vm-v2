# terraform-linux-vm-v2

Terraform module that provisions an Azure Linux Virtual Machine with supporting infrastructure: NIC, SSH key pair (stored in Key Vault), optional data disks, OS patching/maintenance configuration, and backup protection via a Recovery Services Vault policy.

## Features

- Creates (or references an existing) Resource Group
- Provisions a Linux VM with a static private IP
- Auto-generates an RSA 4096-bit SSH key pair; stores the private key in Azure Key Vault
- Attaches optional managed data disks
- Assigns a maintenance configuration for OS patching
- Creates (or references an existing) VM backup policy and enables backup protection

## Usage

```hcl
module "linux_vm" {
  source = "git::https://<YOUR_REPO_URL>.git?ref=main"

  resource_group_name          = "rg-myapp-prod"
  location                     = "germanywestcentral"
  vm_name                      = "vm-myapp-01"
  subnet_id                    = "/subscriptions/.../subnets/default"
  private_ip_address           = "10.0.1.10"
  key_vault_id                 = "/subscriptions/.../vaults/kv-myapp"
  maintenance_configuration_id = "/subscriptions/.../maintenanceConfigurations/mc-weekly"
  recovery_vault_name          = "rsv-myapp"
  lz_rg_name                   = "rg-landingzone"

  data_disks = [
    {
      name         = "vm-myapp-01-data01"
      disk_size_gb = 128
      lun          = 0
    }
  ]

  tags = {
    Environment = "Production"
    Owner       = "TeamA"
  }
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.10 |
| azurerm | ~> 4.0 |
| tls | ~> 4.0 |

## Variables

### Resource Group

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `create_resource_group` | Whether to create a new resource group or reference an existing one. Set to `false` to use a pre-existing resource group. | `bool` | `true` | no |
| `resource_group_name` | Name of the resource group to create or look up. All VM-related resources (NIC, disks, SSH key) are placed in this resource group. | `string` | — | **yes** |
| `location` | Azure region where resources will be deployed. Only used when `create_resource_group = true`; otherwise the location is read from the existing resource group. | `string` | `"germanywestcentral"` | no |

### Virtual Machine

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `vm_name` | Name of the Linux virtual machine. Also used as a prefix for associated resources (NIC: `<vm_name>-nic`, SSH key: `<vm_name>-ssh-key`, Key Vault secret: `<vm_name>-ssh-private-key`). | `string` | — | **yes** |
| `vm_size` | Azure VM size/SKU that defines CPU, memory, and disk performance characteristics. | `string` | `"Standard_D2ls_v5"` | no |
| `admin_username` | The local administrator username created on the VM. SSH key authentication is used (no password). | `string` | `"adminuser"` | no |

### Networking

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `subnet_id` | Full Azure resource ID of the subnet to attach the VM's network interface to. | `string` | — | **yes** |
| `private_ip_address` | Static private IP address assigned to the VM's network interface. Must be a valid unused IP within the specified subnet's address range. | `string` | — | **yes** |

### Key Vault

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `key_vault_id` | Full Azure resource ID of the Key Vault where the auto-generated SSH private key will be stored as a secret. The deploying identity must have `Set` secret permissions on this vault. | `string` | — | **yes** |

### Source Image

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `image_publisher` | Publisher of the marketplace VM image. | `string` | `"RedHat"` | no |
| `image_offer` | Offer name of the marketplace VM image. | `string` | `"RHEL"` | no |
| `image_sku` | SKU of the marketplace VM image. | `string` | `"9-lvm-gen2"` | no |
| `image_version` | Version of the marketplace VM image. Use `"latest"` to always pull the newest release. | `string` | `"latest"` | no |

### OS Disk

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `os_disk_caching` | Host caching mode for the OS disk. Possible values: `None`, `ReadOnly`, `ReadWrite`. | `string` | `"ReadOnly"` | no |
| `os_disk_storage_account_type` | Storage tier for the OS disk. Possible values: `Standard_LRS`, `StandardSSD_LRS`, `Premium_LRS`, `StandardSSD_ZRS`, `Premium_ZRS`. | `string` | `"StandardSSD_LRS"` | no |

### Patching & Maintenance

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `patch_assessment_mode` | How patch assessment is performed. `AutomaticByPlatform` enables Azure-managed assessment. | `string` | `"AutomaticByPlatform"` | no |
| `patch_mode` | How patches are applied. `AutomaticByPlatform` allows Azure Update Manager to orchestrate patching on a schedule. | `string` | `"AutomaticByPlatform"` | no |
| `bypass_platform_safety_checks_on_user_schedule_enabled` | When set to `true`, allows the platform to skip certain safety checks when the VM is patched on a user-defined maintenance schedule. Required when using `AutomaticByPlatform` patch mode with a maintenance configuration. | `bool` | `true` | no |
| `maintenance_configuration_id` | Full Azure resource ID of the maintenance configuration to assign to the VM. Controls the patching/maintenance window. | `string` | — | **yes** |

### Data Disks

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `data_disks` | List of additional managed data disks to create and attach to the VM. Each object supports: `name` (disk resource name), `disk_size_gb` (size in GiB), `lun` (unique logical unit number 0-63), and optional `storage_account_type` (default `Standard_LRS`), `caching` (default `ReadOnly`), `create_option` (default `Empty`). | `list(object)` | `[]` | no |

### Tags

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `tags` | Map of key-value tags applied to the VM and resource group (when created). NIC, SSH key, and disks have `ignore_changes` on tags via lifecycle rules. | `map(string)` | `{}` | no |

### Backup & Recovery

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| `recovery_vault_name` | Name of the existing Recovery Services Vault used for VM backup. Must be in the `lz_rg_name` resource group. | `string` | — | **yes** |
| `lz_rg_name` | Name of the landing zone resource group that contains the Recovery Services Vault and backup policy. | `string` | — | **yes** |
| `create_backup_policy` | Whether to create a new backup policy or reference an existing one by name. Set to `false` to use a policy that already exists in the vault. | `bool` | `true` | no |
| `backup_policy` | Backup policy configuration object. `name` is always required (used to create or look up the policy). Optional fields with defaults: `policy_type` (`V2`), `timezone` (`W. Europe Standard Time`), `backup_frequency` (`Daily`), `backup_time` (`01:00`), `retention_daily_count` (`7`), `instant_restore_retention_daily_count` (`3`). | `object` | `{ name = "Enhanced-Daily-1AM-7d" }` | no |

## Resources Created

| Resource | Description |
|----------|-------------|
| `azurerm_resource_group` | Resource group (optional – controlled by `create_resource_group`) |
| `azurerm_network_interface` | NIC with static private IP |
| `tls_private_key` | RSA 4096-bit SSH key pair |
| `azurerm_ssh_public_key` | Public key registered in Azure |
| `azurerm_linux_virtual_machine` | The Linux VM |
| `azurerm_key_vault_secret` | SSH private key stored in Key Vault |
| `azurerm_maintenance_assignment_virtual_machine` | Maintenance schedule assignment |
| `azurerm_managed_disk` | Data disks (one per entry in `data_disks`) |
| `azurerm_virtual_machine_data_disk_attachment` | Disk-to-VM attachment |
| `azurerm_backup_policy_vm` | Backup policy (optional – controlled by `create_backup_policy`) |
| `azurerm_backup_protected_vm` | Enables VM backup protection |
