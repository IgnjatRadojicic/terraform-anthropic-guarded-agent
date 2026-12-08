# Deliberately unsafe, and written without the module. The policy must reject it.
# Never apply this.

terraform {
  required_providers {
    anthropic = {
      source  = "anthropics/anthropic"
      version = "~> 0.1.0"
    }
  }
}

resource "anthropic_beta_environment" "open" {
  name = "quick-test"

  config = {
    cloud = {
      networking = {
        unrestricted = {}
      }
    }
  }
}

resource "anthropic_beta_agent" "expensive" {
  name  = "quick-test"
  model = { id = "claude-fable-5-2" }
}

resource "anthropic_beta_environment" "wrong_host" {
  name = "quick-test-2"

  config = {
    cloud = {
      networking = {
        limited = {
          allowed_hosts          = ["api.github.com", "evil.example.com"]
          allow_mcp_servers      = false
          allow_package_managers = false
        }
      }
    }
  }
}

resource "anthropic_beta_vault" "keys" {
  display_name = "quick-test"
}

resource "anthropic_beta_vault_credential" "works_anywhere" {
  vault_id = anthropic_beta_vault.keys.id

  auth = {
    environment_variable = {
      secret_name     = "GITHUB_TOKEN"
      secret_value_wo = "not-a-real-secret"
      networking      = { unrestricted = {} }
    }
  }
}

resource "anthropic_beta_deployment" "no_cap" {
  name           = "quick-test"
  environment_id = anthropic_beta_environment.open.id
  agent          = { agent = { id = anthropic_beta_agent.expensive.id } }
  initial_events = [{ user_message = { content = [{ text = { text = "Say hello." } }] } }]
}

resource "anthropic_beta_deployment" "high_cap" {
  name           = "quick-test-2"
  environment_id = anthropic_beta_environment.open.id
  agent          = { agent = { id = anthropic_beta_agent.expensive.id } }
  initial_events = [{ user_message = { content = [{ text = { text = "Say hello." } }] } }]

  # The amount is in cents, so this is $50.
  budget = { limit = { max_list_cost = { amount = "5000", currency = "USD" } } }
}

resource "anthropic_beta_deployment" "every_minute" {
  name           = "quick-test-3"
  environment_id = anthropic_beta_environment.open.id
  agent          = { agent = { id = anthropic_beta_agent.expensive.id } }
  initial_events = [{ user_message = { content = [{ text = { text = "Say hello." } }] } }]
  budget         = { limit = { max_list_cost = { amount = "100", currency = "USD" } } }
  schedule       = { cron = { expression = "* * * * *", timezone = "UTC" } }
}

resource "anthropic_beta_agent" "reads_mail" {
  name        = "quick-test-2"
  model       = { id = "claude-haiku-5-5" }
  mcp_servers = [{ url = { name = "mail", url = "https://mcp.example.com" } }]
  tools       = [{ mcp_toolset = { mcp_server_name = "mail" } }]
}

resource "anthropic_beta_environment" "extra_access" {
  name = "quick-test-3"

  config = {
    cloud = {
      networking = {
        limited = {
          allowed_hosts          = ["api.github.com"]
          allow_mcp_servers      = true
          allow_package_managers = true
        }
      }
    }
  }
}

# Uses parts made by hand, so the policy can't see inside them.
resource "anthropic_beta_deployment" "handmade_parts" {
  name           = "quick-test-4"
  environment_id = "env_handmade"
  vault_ids      = ["vlt_handmade"]
  agent          = { agent = { id = "agent_handmade", version = 1 } }
  initial_events = [{ user_message = { content = [{ text = { text = "Say hello." } }] } }]
  budget         = { limit = { max_list_cost = { amount = "100", currency = "USD" } } }
}

# An approved model that asks an unapproved one for advice.
resource "anthropic_beta_agent" "with_advisor" {
  name       = "quick-test-3"
  model      = { id = "claude-haiku-5-5" }
  multiagent = { multiagent_20261001 = { advisor = { enabled = { model = "claude-fable-5-2" } } } }
}

# A kind of agent that the policy doesn't know.
resource "anthropic_beta_bedrock_agent" "elsewhere" {
  name               = "quick-test"
  model              = { id = "us.anthropic.claude-fable-5-2" }
  execution_identity = { aws_role = { role_arn = "arn:aws:iam::123456789012:role/example" } }
}
