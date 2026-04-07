# Design Notes – LastPass to Azure Key Vault Migration

## Overview

This document covers the migration strategy, consumption patterns, pipeline integration, and key trade-offs for moving application secrets from LastPass into Azure Key Vault.

---

## 1. Migrating Secrets from LastPass to Azure Key Vault

### Migration Approach

Migration is treated as a **one-way, one-time lift** with a short parallel-run period, not an ongoing sync. LastPass is deprecated as a secret store once all consuming systems are confirmed healthy on Key Vault.

**Steps:**

1. **Inventory** – Export a list of secrets from LastPass (names and owners only, not values). Tag each secret with its consuming application and sensitivity level.

2. **Provision Key Vault** – Run the Terraform IaC in this repo to create the vault, managed identities, and RBAC assignments before any secrets are written.

3. **Seed secrets out-of-band** – Never pass secret values through source control, pipeline YAML, or chat. Instead:
   - Use a **one-time seeding script** run by an authorised engineer with `Key Vault Secrets Officer` rights, passing values via environment variables or a secure prompt (e.g. `read -s`).
   - Alternatively, use a pipeline with a **manually triggered stage** where the value is passed as a secret pipeline variable (stored encrypted in AzDO, not in YAML).

4. **Validate consumption** – Confirm each application can retrieve its secret from Key Vault before removing it from LastPass.

5. **Revoke LastPass access** – Remove LastPass entries and revoke any service account credentials that were stored there.

6. **Rotate secrets** – Immediately rotate any secret that was migrated (i.e., generate a new value) so the LastPass copy is permanently invalidated.

### Example: `db-admin-password`

```
LastPass → (engineer reads value securely) → az keyvault secret set
         --vault-name kv-govtest-secrets
         --name db-admin-password
         --value "$DB_ADMIN_PASSWORD"   # env var, never hardcoded
```

Post-migration, the database password is rotated and only the new value lives in Key Vault.

---

## 2. How Applications Should Consume Secrets Securely

### Recommended Pattern: Managed Identity + Azure SDK

Applications hosted in Azure (App Service, AKS, Container Apps, Azure Functions) should use their **User-Assigned Managed Identity** and the Azure SDK's `DefaultAzureCredential`. No credentials are stored in app config.

```python
# Python example (azure-identity + azure-keyvault-secrets)
from azure.identity import DefaultAzureCredential
from azure.keyvault.secrets import SecretClient

credential = DefaultAzureCredential()
client = SecretClient(vault_url="https://kv-govtest-secrets.vault.azure.net/", credential=credential)
secret = client.get_secret("db-admin-password")
db_password = secret.value
```

`DefaultAzureCredential` automatically uses the managed identity when running in Azure, and falls back to developer credentials (az login) locally — the same code works in both environments.

### Secret Access at Startup vs. On-Demand

| Pattern | When to use |
|---|---|
| **Fetch at startup, store in memory** | Long-lived apps; reduces KV call volume; requires restart on rotation |
| **Fetch on each request** | Short-lived workloads; always gets latest value; higher KV call rate |
| **App Service Key Vault references** | Simple apps; KV secret surfaced as an env var automatically by the platform; no SDK code needed |

For most workloads, fetching at startup with a periodic refresh (e.g. every 24 hours) is the right balance.

### What to Avoid

- **Do not** embed secrets in environment variable definitions in Bicep/Terraform templates committed to git.
- **Do not** log or print secret values — treat them as write-only after retrieval.
- **Do not** pass secrets between services as query parameters or HTTP headers without TLS.

---

## 3. How Azure DevOps Should Access Secrets Without Exposing Them in YAML

Two approaches are used in this solution (see `azure-pipelines.yml`):

### Method A – AzureKeyVault Task (Preferred)

```yaml
- task: AzureKeyVault@2
  inputs:
    azureSubscription: $(azureServiceConnection)
    KeyVaultName: kv-govtest-secrets
    SecretsFilter: "db-admin-password"
```

- Fetches named secrets at runtime using the service connection's identity.
- Maps each secret to a pipeline variable **marked as secret automatically** — AzDO masks the value in all log output.
- No secret value ever appears in YAML.

### Method B – Variable Group Linked to Key Vault

In AzDO Library, create a Variable Group linked to the Key Vault. Reference it in YAML with:

```yaml
variables:
  - group: govtest-kv-variable-group
```

- Secrets are fetched at pipeline startup and surfaced as masked variables.
- The group stores only the *reference* to the KV secret, not the value.
- Useful when many pipelines share the same set of secrets.

### Service Connection Security

The ARM service connection used by AzDO should:
- Be backed by a **Service Principal with Federated Identity** (OIDC / Workload Identity Federation) — no client secrets to rotate.
- Hold only `Key Vault Secrets User` on the specific Key Vault (not Contributor on the whole subscription).
- Be scoped to the environment where it's needed (separate connections for dev/prod).

### Approval Gates

The `govtest-production` environment in AzDO is configured with a manual approval gate, ensuring no secret-consuming deployment reaches production without human sign-off.

---

## 4. Assumptions, Trade-offs, and Limitations

### Assumptions

- Applications are hosted in Azure and can use Managed Identity. On-premises or third-party SaaS consumers would require a different approach (e.g., service principal with a client secret stored securely, not Key Vault references).
- A single Key Vault is sufficient for this workload. At scale, multiple vaults per environment (dev/staging/prod) would be used to enforce environment isolation.
- The organisation has an existing Azure DevOps organisation and ARM service connection setup.
- OIDC-based service connections are available (Azure DevOps supports this from 2023+).

### Trade-offs

| Decision | Rationale | Trade-off |
|---|---|---|
| **RBAC mode over access policies** | Unified, auditable Azure AD-based authorisation | Slightly more complex initial role assignment; not available in Azure China regions |
| **User-Assigned over System-Assigned Identity** | Can be pre-created by IaC; can be shared across resources; survives resource deletion | Slightly more IaC to manage; one more resource to track |
| **Single vault** | Simplicity; suits a single environment scenario | In multi-env setups, one vault per environment is safer (blast radius isolation) |
| **Soft-delete + purge protection enabled** | Prevents accidental permanent loss | Vault name cannot be reused for 90 days after deletion; complicates tear-down in CI |
| **network_acls default deny** | Reduces vault's attack surface | Requires explicit allow-listing of app subnets and pipeline agent IPs; more operational overhead |
| **Fetch at startup** | Reduces Key Vault API calls; stays within free tier limits | App must be restarted to pick up a rotated secret |

### Limitations

- **No secret rotation automation** is included. Azure Key Vault supports automatic rotation for supported Azure services (SQL, Storage keys). For custom passwords like `db-admin-password`, a rotation Function App would be the next step.
- **No private endpoint** is configured (would require a VNet). For a government/regulated environment, replacing the IP allow-list with a private endpoint and private DNS zone is strongly recommended.
- **Terraform state** backend is shown as a commented placeholder. Real deployments require a pre-existing storage account for remote state; bootstrapping this is a chicken-and-egg problem typically solved with a one-time local `init` or a separate bootstrap Terraform root.
