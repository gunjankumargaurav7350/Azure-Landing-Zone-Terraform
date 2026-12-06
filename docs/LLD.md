# Low-Level Design — Azure Landing Zone (Terraform)

## Parent & Child Composition (`environments/dev/`)
- **Terraform Core:** `~> 1.14.0` (CI pinned to `1.14.7`)
- **Providers (`environments/dev/versions.tf`):**
  - `hashicorp/azurerm` (`~> 4.0`, locked at `4.81.0` for `linux_amd64` + `windows_amd64`)
  - `hashicorp/tls` (`~> 4.0`, locked at `4.4.2` for `linux_amd64` + `windows_amd64`)

## Explicit `depends_on` Dependency Contracts (`environments/dev/main.tf`)
| Dependent Module | Explicit `depends_on` Targets | Reason |
| :--- | :--- | :--- |
| `module.nsg_association` | `module.subnet`, `module.network_security_group` | Ensures subnets and NSG rules exist prior to association |
| `module.route_table_association` | `module.subnet`, `module.route_table`, `module.nsg_association` | Serializes subnet writes after NSG association |
| `module.aks` | `module.route_table_association`, `module.nsg_association`, `module.azure_firewall`, `module.log_analytics` | Prevents `ExistingRouteTableNotAssociatedWithSubnet` under UDR egress |
| `module.linux_vm` | `module.network_interface`, `module.nsg_association`, `module.route_table_association`, `tls_private_key.linux_vm_ssh` | Ensures NIC, subnet UDR/NSG, and RSA SSH key readiness |
| `module.application_gateway` | `module.nsg_association`, `module.route_table_association`, `module.public_ip` | Avoids concurrent subnet write conflicts on `snet-appgw-dev` |
| `module.private_endpoint` | `module.nsg_association`, `module.route_table_association`, `module.key_vault`, `module.storage_account`, `module.private_dns` | Avoids concurrent subnet write conflicts on `snet-private-endpoint-dev` |
| `module.vm_backup` | `module.recovery_services_vault`, `module.backup_policy`, `module.linux_vm` | Guarantees vault, retention policy, and VM exist before backup binding |

## Compute & Image Baseline
| Workload | SKU | Family | Region / Zone | Image / K8s Version |
| :--- | :--- | :--- | :--- | :--- |
| `vm-agent-dev` | `Standard_D2s_v4` | `standardDSv4Family` (2 vCPUs) | `Central India` / Zone `1` | `Canonical / ubuntu-24_04-lts / server / latest` (Gen2) |
| `aks-vcp-dev` | `Standard_D2s_v4` | `standardDSv4Family` (2 vCPUs, 1 node) | `Central India` | Kubernetes `1.35.6`, `network_plugin = azure`, `outbound_type = userDefinedRouting` |

## CI/CD Pipeline Flow

```mermaid
flowchart LR
    PUSH["Push / PR (main, feature/*)"] --> FMT["terraform fmt -check -recursive"]
    FMT --> VAL["terraform -chdir=environments/dev init -backend=false + validate"]
    VAL --> LINT["tflint --recursive"]
    LINT --> SEC["TruffleHog + Checkov + Trivy"]
    SEC --> COND{"Azure OIDC / Service Connection Set?"}
    COND -- "Yes" --> PLAN["terraform plan / apply (Stage 3 / Job 3)"]
    COND -- "No" --> DONE["Pass Offline Quality & Security Gates"]
```

- **GitHub Actions:** [`.github/workflows/terraform-ci-cd.yml`](../.github/workflows/terraform-ci-cd.yml) — runs `Format Check (Root & Modules)`, `Init and Validate (environments/dev)`, `TFLint`, `Security Scan`, and conditional `Terraform Plan (OIDC)`.
- **Azure DevOps:** [`azure-pipelines.yml`](../azure-pipelines.yml) — Stage 1 (`Format, Validate & TFLint`), Stage 2 (`Checkov & Trivy`), and Stage 3 (`deployment: apply_dev` when `azureServiceConnection` is configured).
