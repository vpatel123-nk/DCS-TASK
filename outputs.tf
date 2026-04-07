# ──────────────────────────────────────────────────────────────────────────────
# outputs.tf
# Exposes the values most commonly needed by downstream systems
# (pipelines, app config, other Terraform root modules).
# ──────────────────────────────────────────────────────────────────────────────

output "key_vault_name" {
  description = "The name of the provisioned Azure Key Vault."
  value       = azurerm_key_vault.main.name
}

output "key_vault_uri" {
  description = "The HTTPS URI of the Key Vault (used by SDKs and pipelines to resolve secrets)."
  value       = azurerm_key_vault.main.vault_uri
}

output "managed_identity_name" {
  description = "Name of the User-Assigned Managed Identity created for the workload."
  value       = azurerm_user_assigned_identity.app.name
}

output "managed_identity_principal_id" {
  description = "Object (principal) ID of the Managed Identity used for additional role assignments."
  value       = azurerm_user_assigned_identity.app.principal_id
}

output "managed_identity_client_id" {
  description = "Client ID of the Managed Identity used by Azure SDK DefaultAzureCredential."
  value       = azurerm_user_assigned_identity.app.client_id
}

output "resource_group_name" {
  description = "Name of the Resource Group containing all provisioned resources."
  value       = azurerm_resource_group.main.name
}
