# Azure Key Vault – Secrets Migration Solution

> **Take-home task submission** – Senior Platform Engineer (Cloud)  
> Demonstrates migrating application secrets from LastPass to Azure Key Vault using Terraform IaC and a secure Azure DevOps pipeline.

---

## Repository Structure

```
.
├── azure-pipelines.yml          # CI/CD pipeline (validate → plan → apply → consume)
├── README.md                    # This file
├── design.md                    # Migration strategy and design decisions
└── iac/
    ├── main.tf                  # Core Azure resources
    ├── variables.tf             # Input variable definitions
    ├── outputs.tf               # Exported values
    └── terraform.tfvars.example # Placeholder values (copy → terraform.tfvars)
```

---

## What This Solution Provisions

| Resource | Name pattern | Purpose |
|---|---|---|
| Resource Group | `rg-govtest-secrets` | Container for all resources |
| Azure Key Vault | `kv-govtest-secrets` | Secure secret store (RBAC mode, soft-delete, purge protection) |
| User-Assigned Managed Identity | `id-govtest-app` | Runtime identity for the workload (no credentials) |
| Role Assignment | Key Vault Secrets User | Least-privilege read-only access for the managed identity |
| Role Assignment | Key Vault Secrets Officer | Write access for the deploying principal (CI/CD or engineer) |
| Key Vault Secret | `db-admin-password` | Example secret migrated from LastPass (placeholder value) |
| Diagnostic Settings | *(optional)* | Audit log forwarding to Log Analytics |

---

## Quick Start (authoring / review only – no live Azure required)

### Prerequisites

- [Terraform](https://developer.hashicorp.com/terraform/install) ≥ 1.5
- [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli) (for local auth)

### Validate the IaC locally (no Azure credentials needed)

```bash
cd iac

# Initialise without a remote backend
terraform init -backend=false

# Check formatting
terraform fmt -check -recursive .

# Validate configuration
terraform validate
```

### Review the plan (requires Azure access)

```bash
# Copy and populate the example vars file
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your subscription ID etc.

# Authenticate
az login

# Initialise with remote state (update backend values in main.tf first)
terraform init

# Plan
terraform plan \
  -var="govtest_subscription_id=$(az account show --query id -o tsv)"
```

---

## Key Design Decisions

### 1. RBAC Mode (not Access Policies)

Key Vault is created with `enable_rbac_authorization = true`. This is the modern approach recommended by Microsoft:

- All access control is managed through Azure AD RBAC — the same model used across all other Azure resources.
- Eliminates the older per-vault "access policies" system, which was separate from Azure RBAC and harder to audit centrally.
- Role assignments are scoped to the vault and follow standard Azure IAM patterns.

### 2. Least-Privilege Access

The managed identity receives only **`Key Vault Secrets User`** — the narrowest built-in role that allows reading secrets. It cannot:
- Create or update secrets
- Delete secrets
- Access keys or certificates

The CI/CD service principal receives **`Key Vault Secrets Officer`** — write access for seeding secrets during provisioning, scoped to this vault only.

### 3. Network Isolation

`network_acls` is set to `default_action = "Deny"`. The vault rejects all inbound requests that don't originate from:
- Azure trusted services (`bypass = "AzureServices"`)
- Explicitly allow-listed IP ranges or VNet subnets

This prevents access from arbitrary internet sources even if credentials were somehow compromised.

### 4. Managed Identity over Service Principal Secrets

The workload uses a **User-Assigned Managed Identity** rather than a service principal with a client secret. This means:
- No credential to store, rotate, or accidentally leak
- Identity is managed by Azure AD, not the application team
- The same identity can be pre-created by Terraform and assigned to multiple resources

### 5. Pipeline Security

The `azure-pipelines.yml` demonstrates two approaches to secret consumption:

- **AzureKeyVault task** – fetches secrets at runtime and maps them to masked pipeline variables
- **Variable Group** linked to Key Vault – secrets never stored in AzDO, fetched on pipeline start

In both cases the secret value is masked (`***`) in all pipeline log output by Azure DevOps automatically.

---

## Secret Migration Flow

```
LastPass                    Azure Key Vault             Application
─────────                   ───────────────             ───────────
db-admin-password  ──→  (engineer seeds via CLI)  ──→  Managed Identity
(deprecated)             kv-govtest-secrets             → SDK reads secret
                         /secrets/db-admin-password     → uses in memory
                                  ↑
                         Azure DevOps Pipeline
                         (AzureKeyVault task)
```

See [`design.md`](design.md) for the full migration strategy and trade-offs.

---

## Variables Reference

| Variable | Required | Description |
|---|---|---|
| `govtest_subscription_id` | ✅ Yes | Azure Subscription ID |
| `govtest_location` | No (default: `australiaeast`) | Azure region |
| `govtest_resource_group_name` | No (default: `rg-govtest-secrets`) | Resource Group name |
| `govtest_key_vault_name` | No (default: `kv-govtest-secrets`) | Key Vault name (must be globally unique) |
| `govtest_service_name` | No (default: `govtest-app`) | Workload name (used in resource naming) |
| `log_analytics_workspace_id` | No | Resource ID of Log Analytics Workspace for audit logs |
| `tags` | No | Map of tags applied to all resources |

## Outputs Reference

| Output | Description |
|---|---|
| `key_vault_name` | Name of the provisioned Key Vault |
| `key_vault_uri` | HTTPS URI used by SDKs and pipelines |
| `managed_identity_name` | Name of the User-Assigned Managed Identity |
| `managed_identity_principal_id` | Object ID (for additional role assignments) |
| `managed_identity_client_id` | Client ID (used by `DefaultAzureCredential`) |
| `resource_group_name` | Resource Group name |

---

## Pipeline Stages

```
Validate ──→ Plan ──→ [Manual Approval] ──→ Apply ──→ ConsumeSecret
  (all)    (main)           (prod)         (main)       (main)
```

| Stage | Trigger | Purpose |
|---|---|---|
| **Validate** | Every push / PR | `terraform fmt` + `terraform validate` — fast feedback |
| **Plan** | `main` branch only | Generate and publish plan artifact |
| **Apply** | `main` + approval gate | Apply the plan with a human in the loop |
| **ConsumeSecret** | After Apply | Demonstrate secret retrieval via AzureKeyVault task |

---

## Assumptions

- No live Azure environment is available; all validation is done locally with `terraform validate`.
- The Key Vault name must be globally unique — append a short random suffix if `kv-govtest-secrets` is already taken.
- Applications consuming secrets are Azure-hosted (Managed Identity is available). External consumers would require a different pattern.
- Secret rotation automation is out of scope for this exercise but would be the next engineering step.
