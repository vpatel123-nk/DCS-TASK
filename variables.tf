# ──────────────────────────────────────────────────────────────────────────────
# variables.tf
# Required variables follow the govtest_ naming convention specified in the task.
# Defaults are placeholder values; override via a .tfvars file or pipeline vars.
# ──────────────────────────────────────────────────────────────────────────────

variable "govtest_subscription_id" {
  description = "Azure Subscription ID where resources will be deployed."
  type        = string
  # No default – must be supplied at runtime (pipeline var or tfvars).
}

variable "govtest_location" {
  description = "Azure region for all resources (e.g. australiaeast)."
  type        = string
  default     = "australiaeast"
}

variable "govtest_resource_group_name" {
  description = "Name of the Resource Group to create."
  type        = string
  default     = "rg-govtest-secrets"
}

variable "govtest_key_vault_name" {
  description = "Globally unique name for the Azure Key Vault (3–24 alphanumeric/hyphens)."
  type        = string
  default     = "kv-govtest-secrets"
}

variable "govtest_service_name" {
  description = "Logical name of the workload / application that will consume secrets."
  type        = string
  default     = "govtest-app"
}

# ── Optional extras ────────────────────────────────────────────────────────────

variable "log_analytics_workspace_id" {
  description = "(Optional) Resource ID of an existing Log Analytics Workspace for diagnostic settings."
  type        = string
  default     = "" # Leave empty to skip diagnostic settings
}

variable "tags" {
  description = "Tags applied to all resources."
  type        = map(string)
  default = {
    environment = "govtest"
    managed-by  = "terraform"
    owner       = "platform-engineering"
  }
}
