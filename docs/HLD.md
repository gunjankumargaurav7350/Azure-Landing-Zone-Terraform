# High-Level Design — Azure Landing Zone (Terraform)

## Overview
Modular Azure Landing Zone baseline deploying segmented Hub-and-Spoke networking, security boundaries, compute workloads (Linux agent VM + AKS cluster), observability, and recovery services using a **Parent (`environments/dev`) + Child (`modules/*`)** composition architecture with `for_each`.

## Resource Group Segmentation
| Key | Resource Group Name | Primary Workloads |
| :--- | :--- | :--- |
| `network` | `rg-vcp-network-dev` | VNet, Subnets, NSGs, Route Tables, Azure Firewall, Bastion, App Gateway, Public IPs, Private DNS, Private Endpoints |
| `compute` | `rg-vcp-compute-dev` | Linux Agent VM (`vm-agent-dev`), NICs, ACR (`acrvcpdev001`), AKS (`aks-vcp-dev`) |
| `storage` | `rg-vcp-storage-dev` | Terraform/Diagnostic Storage Account & Containers |
| `security` | `rg-vcp-security-dev` | Azure Key Vault, Managed Identity |
| `monitoring` | `rg-vcp-monitoring-dev` | Log Analytics Workspace, Action Groups, Metric Alerts, Recovery Services Vault & Backup Policies |

## Architecture & Provisioning Sequencing

```mermaid
flowchart TB
    RG["Resource Groups (for_each: 5 RGs)"] --> VNET["VNet + Subnets + NSGs + Public IPs + FW Policy"]
    VNET --> NSG_ASSOC["NSG Subnet Associations"]
    VNET --> FW["Azure Firewall (AzureFirewallSubnet)"]
    FW --> RT["Route Table (0.0.0.0/0 -> Firewall Private IP)"]
    NSG_ASSOC & RT --> RT_ASSOC["Route Table Subnet Associations"]
    RT_ASSOC -->|"depends_on prevents UDR & 409 subnet races"| WORKLOADS["AKS (userDefinedRouting) / Linux VM / AppGW / Private Endpoints"]
    WORKLOADS --> OBS_DR["Monitor Alerts & VM Backup Protection (depends_on: RSV, Policy, VM)"]
```

## Key Design Decisions & Guardrails
1. **UDR & Subnet Serialization (`depends_on`):**
   - `aks` uses `outbound_type = "userDefinedRouting"`, so `azurerm_kubernetes_cluster` fails (`ExistingRouteTableNotAssociatedWithSubnet`) unless `module.route_table_association` completes first.
   - `nsg_association` -> `route_table_association` -> subnet consumers (`aks`, `linux_vm`, `application_gateway`, `private_endpoint`) are ordered explicitly via `depends_on` to eliminate Azure HTTP 409 `AnotherOperationInProgress` subnet lock conflicts.
2. **Compute SKU Quota Compliance (`Central India`):**
   - Both `vm-agent-dev` and `aks-vcp-dev` use `Standard_D2s_v4` (`standardDSv4Family`, 2 vCPU each = 4 vCPU total against a 10-core regional limit) rather than `Standard_D2s_v5` where `standardDSv5Family` quota is 0.
3. **Resilient SSH Key Handling (`hashicorp/tls`):**
   - `environments/dev` generates a fallback 4096-bit RSA key via `tls_private_key.linux_vm_ssh` whenever `var.admin_ssh_public_key` and `~/.ssh/id_rsa.pub` are absent, keeping CI validation and Azure `apply` clean across ephemeral build runners.
4. **AzureRM `~> 4.0` Recovery Services Vault Alignment:**
   - Removed deprecated `soft_delete_enabled` from `modules/recovery-services-vault`; AzureRM v4+ enforces Soft Delete by default under Azure's Secure-by-Default policy.
