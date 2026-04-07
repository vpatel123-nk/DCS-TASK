# ──────────────────────────────────────────────────────────────────────────────
# main.tf
# Provisions:
#   • Resource Group
#   • Azure Key Vault (RBAC mode, soft-delete, purge protection)
#   • User-Assigned Managed Identity for the workload
#   • RBAC role assignment – Key Vault Secrets User (least privilege)
#   • One example secret (placeholder value)
#   • Optional: Diagnostic Settings → Log Analytics
# ──────────────────────────────────────────────────────────────────────────────

terraform {
  required_version = ">= 1.5"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.100"
    }
  }

  # ── Remote state (placeholder) ──────────────────────────────────────────────
  # backend "azurerm" {
  #   resource_group_name  = "rg-tfstate"
  #   storage_account_name = "sttfstategovtest"
  #   container_name       = "tfstate"
  #   key                  = "keyvault/terraform.tfstate"
  # }
}

provider "azurerm" {
  subscription_id = var.govtest_subscription_id
  features {
    key_vault {
      # Prevent accidental permanent deletion during development.
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = true
    }
  }
}

# ── Data sources ───────────────────────────────────────────────────────────────

# Resolve the current caller's identity so we can grant it temporary admin
# rights during the initial secret seeding (CI/CD service principal).
data "azurerm_client_config" "current" {}

# ── Resource Group ─────────────────────────────────────────────────────────────

resource "azurerm_resource_group" "main" {
  name     = var.govtest_resource_group_name
  location = var.govtest_location
  tags     = var.tags
}

# ── User-Assigned Managed Identity ────────────────────────────────────────────
# Applications running in Azure (App Service, AKS, Container Apps, etc.) assume
# this identity at runtime. No credentials are ever stored or rotated manually.

resource "azurerm_user_assigned_identity" "app" {
  name                = "id-${var.govtest_service_name}"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = var.tags
}

# ── Azure Key Vault ────────────────────────────────────────────────────────────

resource "azurerm_key_vault" "main" {
  name                = var.govtest_key_vault_name
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tenant_id           = data.azurerm_client_config.current.tenant_id

  # RBAC mode is the modern, recommended approach. It removes the older
  # per-vault access policy model and instead uses Azure AD RBAC uniformly.
  enable_rbac_authorization = true

  sku_name = "standard" 

  # Retain secrets for 90 days after deletion to allow recovery.
  soft_delete_retention_days = 90

  # Prevents permanent deletion even by vault owners – important for prod.
  purge_protection_enabled = true

  # ── Network rules ──────────────────────────────────────────────────────────
  # Default deny; allow only Azure services and specific trusted subnets.
  # Adjust ip_rules / virtual_network_subnet_ids for your environment.
  network_acls {
    bypass         = "AzureServices" # Allows ARM/Diagnostics through
    default_action = "Deny"
    ip_rules       = []              # e.g. ["203.0.113.0/24"] for office IP
    virtual_network_subnet_ids = []  # e.g. subnet ID of app subnet
  }

  tags = var.tags
}

# ── RBAC: Managed Identity → Key Vault Secrets User ───────────────────────────
# "Key Vault Secrets User" = Get + List secrets only. No write, no key/cert ops.
# This is the minimum permission needed for an app to read a secret at runtime.

resource "azurerm_role_assignment" "app_secrets_user" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.app.principal_id
}

# ── RBAC: Deploying principal → Key Vault Secrets Officer ─────────────────────
# The CI/CD service principal (or engineer running Terraform) needs write access
# to seed secrets during provisioning. Scoped to this vault only.

resource "azurerm_role_assignment" "deployer_secrets_officer" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# ── Example Secret ─────────────────────────────────────────────────────────────
# Placeholder for the db-admin-password migrated from LastPass.
# In a real migration the value would come from a secure input (pipeline secret
# variable, sealed Terraform input, or a one-time seeding script) – never
# committed to source control.

resource "azurerm_key_vault_secret" "db_admin_password" {
  name         = "db-admin-password"
  value        = "REPLACE_ME_AT_SEEDING_TIME" # Placeholder – see design.md
  key_vault_id = azurerm_key_vault.main.id

  content_type = "text/plain"

  # Optional: set an expiry to force rotation review.
  # expiration_date = "2026-01-01T00:00:00Z"

  tags = merge(var.tags, {
    secret-source = "migrated-from-lastpass"
    rotate-by     = "2025-12-31"
  })

  # Ensure the deployer role assignment exists before writing the secret.
  depends_on = [azurerm_role_assignment.deployer_secrets_officer]
}

# ── Optional: Diagnostic Settings → Log Analytics ─────────────────────────────
# Captures audit logs (who accessed which secret and when).
# Skipped if log_analytics_workspace_id variable is left empty.

resource "azurerm_monitor_diagnostic_setting" "key_vault" {
  count = var.log_analytics_workspace_id != "" ? 1 : 0

  name                       = "diag-${var.govtest_key_vault_name}"
  target_resource_id         = azurerm_key_vault.main.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category = "AuditEvent" # Secret read/write/delete operations
  }

  metric {
    category = "AllMetrics"
    enabled  = true
  }
}
