# Holds the agent's secrets at Anthropic. Only created when there are secrets.
resource "anthropic_beta_vault" "this" {
  count = length(var.secrets) > 0 ? 1 : 0

  display_name        = var.name
  metadata            = local.metadata
  deletion_protection = var.deletion_protection
}

# The sandbox sees an environment variable that holds a placeholder. Anthropic
# swaps in the real value when a request leaves for one of the allowed hosts.
resource "anthropic_beta_vault_credential" "this" {
  for_each = var.secrets

  vault_id     = anthropic_beta_vault.this[0].id
  display_name = each.key
  metadata     = local.metadata

  auth = {
    environment_variable = {
      secret_name = each.key

      # Write-only: sent to Anthropic, never saved in state or plans.
      secret_value_wo         = var.secret_values[each.key]
      secret_value_wo_version = each.value.version

      networking = {
        limited = {
          allowed_hosts = sort(each.value.allowed_hosts)
        }
      }

      # Headers are where APIs expect tokens. Leaving the body out means the real
      # value is never added to content, such as an issue. The agent can still read
      # it if the host repeats a header in its answer, as api.github.com does.
      injection_location = {
        header = true
        body   = false
      }
    }
  }
}
