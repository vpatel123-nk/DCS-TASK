# ──────────────────────────────────────────────────────────────────────────────
# terraform.tfvars.example
# ──────────────────────────────────────────────────────────────────────────────

govtest_subscription_id     = "00000000-0000-0000-0000-000000000000" # Replace with real subscription ID
govtest_location            = "australiaeast"
govtest_resource_group_name = "rg-govtest-secrets"
govtest_key_vault_name      = "kv-govtest-secrets"
govtest_service_name        = "govtest-app"

# Optional – remove or leave empty to skip Log Analytics diagnostics
log_analytics_workspace_id = ""

tags = {
  environment = "govtest"
  managed-by  = "terraform"
  owner       = "platform-engineering"
}
