# Technical Overview

## Purpose of the Module
This repository delivers a production-ready Terraform module that provisions a hardened Azure Linux virtual machine along with the surrounding operational guardrails. The module encapsulates the entire life cycle of a single VM, including networking, access, maintenance, and backup. It is designed for landing-zone scenarios where teams need a reusable blueprint that can optionally interoperate with pre-existing resource groups and backup policies.

## Repository Layout and Responsibilities

| File | Responsibility |
|------|----------------|
| `versions.tf` | Declares Terraform core and provider version constraints (`terraform >= 1.10`, `azurerm ~> 4.0`, `tls ~> 4.0`). The Azurerm provider block is intentionally commented out so that consuming configurations can supply their own provider settings (credentials, features, AzureRM blocks). |
| `var.tf` | Defines all configurable inputs to the module, including default values, optional structures, and type constraints. This file documents the surface area that callers can customise (network, OS image, maintenance, backup, tags, etc.). |
| `rg.tf` | Handles creation-or-reference logic for the resource group, exposing the chosen name and location through locals for downstream resources. Uses the `count` meta-argument to toggle between `azurerm_resource_group` and `data.azurerm_resource_group` depending on `var.create_resource_group`. |
| `vm.tf` | Implements the majority of infrastructure resources: network interface, TLS key pair, SSH public key registration, VM definition, Key Vault secret, maintenance assignment, managed data disks, disk attachments, and backup protection. Dynamic constructs (`for_each`, `count`) are used to accommodate optional disks and backups. |
| `rsv_policy.tf` | Mirrors the create-or-import pattern for Recovery Services Vault backup policies, resolving the policy ID via locals for use by the VM backup-protection resource. |
| `README.md` | Consumer-facing documentation that describes the module at a high level, including quick-start usage and variable tables. |

## Execution Flow and Dependency Graph

1. **Resource group resolution (`rg.tf`)**
   - If `var.create_resource_group` is `true`, an `azurerm_resource_group` resource is created. Otherwise a `data.azurerm_resource_group` data source is queried.
   - Two locals (`local.resource_group_name`, `local.location`) normalise the downstream inputs regardless of the creation path.

2. **Network interface (`vm.tf`)**
   - `azurerm_network_interface` consumes the resolved RG and location. The static private address is provided directly via `var.private_ip_address`, with allocation mode pinned to `Static`.

3. **SSH credential generation (`vm.tf`)**
   - A 4096-bit RSA key pair is generated via `tls_private_key`.
   - The public key is imported into Azure with `azurerm_ssh_public_key`, enabling Azure to reuse the key across VMs if needed. Lifecycle rules ignore tag mutations to avoid drift when Azure auto-updates tag metadata.
   - The private key is subsequently written to the specified Key Vault (`azurerm_key_vault_secret`). This requires the caller to ensure the deploying principal has `set` permission on secrets.

4. **Linux VM provisioning (`vm.tf`)**
   - `azurerm_linux_virtual_machine` binds the NIC, SSH key, OS image configuration, and admin username. Patch orchestration settings are exposed as variables so that callers can align with enterprise maintenance windows. The resource also attaches boot diagnostics, leveraging the default storage managed by Azure.

5. **Maintenance configuration assignment (`vm.tf`)**
   - `azurerm_maintenance_assignment_virtual_machine` associates the VM with an Azure Maintenance Configuration supplied via `var.maintenance_configuration_id`, enabling platform-managed updates during defined windows.

6. **Optional managed data disks (`vm.tf`)**
   - `azurerm_managed_disk` and `azurerm_virtual_machine_data_disk_attachment` use a keyed `for_each` map derived from `var.data_disks`. Each disk object can override storage tier, caching mode, LUN, and create options, supporting both empty disks and pre-created snapshots if desired.

7. **Backup policy resolution (`rsv_policy.tf`)**
   - The module can create a new VM backup policy (`azurerm_backup_policy_vm`) or bind to an existing one (`data.azurerm_backup_policy_vm`). Local `backup_policy_id` exposes the resulting identifier to keep consumers agnostic of the code path.

8. **VM backup enablement (`vm.tf`)**
   - `azurerm_backup_protected_vm` is conditionally created based on `var.enable_vm_backup`. It wires the VM to the resolved Recovery Services Vault policy, requiring the caller to specify both the vault name and its resource group (`var.lz_rg_name`).

Terraform inherently tracks inter-resource dependencies via argument references. For example, the VM resource depends on the NIC and SSH key through explicit references, and the backup-protected VM depends on both the VM and backup policy local. No explicit `depends_on` clauses are required.

## Input Surfaces and Customisation

Key variable groups exposed in `var.tf`:

- **Resource Group Controls**: `create_resource_group`, `resource_group_name`, `location` allow consumers to adopt the module across greenfield and brownfield target resource groups.
- **Compute Configuration**: `vm_name`, `vm_size`, `admin_username`, and image parameters (`image_publisher`, `image_offer`, `image_sku`, `image_version`) define the VM profile. Defaults favour RHEL 9 on Gen2 hardware.
- **Networking**: `subnet_id` and `private_ip_address` require the caller to supply an existing subnet resource ID and a unique static address, ensuring the module stays stateless with respect to virtual network management.
- **Key Vault Integration**: `key_vault_id` enforces centralised key storage. The module assumes no Key Vault creation and expects the target vault to exist.
- **Maintenance & Patching**: Variables expose Azure Update Manager settings, including toggling platform safety checks for user-defined schedules.
- **Data Disks**: `data_disks` supports attaching zero or more disks with per-disk configuration, enabling patterns like log/data separation.
- **Backup & Recovery**: `create_backup_policy`, `backup_policy`, `enable_vm_backup`, `recovery_vault_name`, `lz_rg_name` provide flexible control over backup policy creation and association, supporting both shared vault policies and module-managed policies.
- **Tagging**: `tags` is applied to key resources (VM, NIC, disks) while ignoring downstream Azure tag mutations to reduce churn in Terraform state.

## Providers and External Dependencies
- **AzureRM (`hashicorp/azurerm ~> 4.0`)**: Supplies resources for Azure infrastructure. The module intentionally omits the provider block so that consumers can configure authentication, features, and subscription context externally.
- **TLS (`hashicorp/tls ~> 4.0`)**: Generates RSA key pairs locally during plan/apply. Because the private key is handled in-memory before being stored in Key Vault, ensure Terraform state is secured (remote backend with encryption / state file access controls).

Consumers must initialise these providers in the root module before invoking this module. Example:

```hcl
terraform {
  required_version = ">= 1.10"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}
}
```

## Operational Considerations

- **State Safety**: The module relies on locals to switch between created and data-sourced resources. Terraform state must be preserved across runs; otherwise drift may occur (e.g., recreated resource group when it should be referenced).
- **Permissions**: Deploying identities need sufficient Azure RBAC rights: resource group creation (if enabled), NIC/VM management, Key Vault secret set permissions, Recovery Services Vault policy management, and maintenance assignment rights.
- **Static IP Allocation**: Ensure the specified `private_ip_address` is free. Terraform does not validate IP availability; failures surface during apply.
- **Backup Policy Idempotency**: When `create_backup_policy` is `false`, the module expects the named policy to exist. When `true`, the configuration object is applied each run; changes in defaults (e.g., retention) will be applied to the policy, impacting all VMs bound to it.
- **Secret Management**: The SSH private key is persisted in Key Vault but is also present in the Terraform state file in clear text by default. Use sensitive state storage (remote backend with encryption and RBAC) or add a `sensitive = true` output in the root module to avoid exposing the value.
- **Tag Updates**: Lifecycle blocks ignore tag changes on certain resources to prevent Azure-populated tags (such as `Hidden-Link:` prefixes) from causing perpetual drift. If you rely on Terraform to manage tags centrally, remove or adjust these lifecycle rules.

## Extending the Module

- **Multiple NICs or Public IPs**: Introduce additional input objects and extend `azurerm_network_interface` definitions. Consider exposing a list of NIC configurations and converting the single NIC resource into a `for_each` pattern.
- **Custom Images**: Support Shared Image Gallery by adding optional `source_image_id` input and using conditional logic in the VM resource to switch between `source_image_reference` and `source_image_id`.
- **Monitoring Integration**: Add optional diagnostics settings to push guest metrics to Log Analytics or Azure Monitor (requires new provider resources and permissions).
- **OS Configuration**: Pair with cloud-init or custom script extensions by adding Modules for `azurerm_virtual_machine_extension` resources.

## Testing and Validation Recommendations

- **Pre-Deployment**: Run `terraform validate` and `terraform plan` to confirm configuration correctness. Consider policy as code checks (Terraform Cloud/Enterprise run tasks, OPA, InSpec) to enforce guardrails.
- **Post-Deployment**: Verify VM accessibility via SSH using the admin username and Key Vault-stored private key. Confirm maintenance configuration attachments through Azure Portal or CLI (`az maintenance assignment list`). Ensure the Recovery Services Vault shows the VM as protected and aligns with the expected backup schedule.

## Known Limitations

- The module does not manage network security (NSGs, firewalls). Consumers must assure network paths and security rules are in place.
- No outputs are defined in the current codebase (e.g., VM ID, NIC ID). Consider adding outputs in a future revision to simplify downstream integrations.
- The module assumes a single availability zone and no availability set. Enhancements would be required for zone-specific deployments or virtual machine scale sets.
