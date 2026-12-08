output "workspace_id" {
  description = "ID of the team's workspace."
  value       = anthropic_workspace.this.id
}

output "service_account_id" {
  description = "ID of the service account the pipeline acts as."
  value       = anthropic_service_account.deploy.id
}

output "federation_rule_id" {
  description = "ID of the login rule. The pipeline needs it to log in. It is not a secret."
  value       = anthropic_federation_rule.deploy.id
}
