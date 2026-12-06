output "deployment_id" {
  description = "ID of the deployment. Start runs through it, so that the sandbox and spending cap always apply."
  value       = anthropic_beta_deployment.this.id
}

output "agent_id" {
  description = "ID of the agent."
  value       = anthropic_beta_agent.this.id
}

output "agent_version" {
  description = "Current version of the agent. It goes up when the agent changes, such as when you edit its prompt."
  value       = anthropic_beta_agent.this.version
}

output "environment_id" {
  description = "ID of the environment that sandboxes are made from."
  value       = anthropic_beta_environment.this.id
}

output "vault_id" {
  description = "ID of the vault, or null when the agent has no secrets."
  value       = one(anthropic_beta_vault.this[*].id)
}
