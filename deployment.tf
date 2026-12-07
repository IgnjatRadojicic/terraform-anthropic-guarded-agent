# Joins the agent, its sandbox and its secrets, and says what each run does and
# how much it can spend.
resource "anthropic_beta_deployment" "this" {
  name           = var.name
  description    = "Runs the ${var.name} agent in its restricted sandbox."
  metadata       = local.metadata
  environment_id = anthropic_beta_environment.this.id
  vault_ids      = anthropic_beta_vault.this[*].id

  # Without the version, runs would stay on the agent's first version and never
  # pick up a new prompt.
  agent = {
    agent = {
      id      = anthropic_beta_agent.this.id
      version = anthropic_beta_agent.this.version
    }
  }

  # Anthropic stops a run after the step that reaches this limit, so a run can go
  # over by about one step. The amount is in cents.
  budget = {
    limit = {
      max_list_cost = {
        amount   = format("%.0f", var.max_run_cost_usd * 100)
        currency = "USD"
      }
    }
  }

  initial_events = [
    {
      user_message = {
        content = [
          { text = { text = var.task } },
        ]
      }
    },
  ]

  # Without a schedule, runs only start by hand.
  schedule = var.schedule == null ? null : {
    cron = {
      expression = var.schedule.cron
      timezone   = var.schedule.timezone
    }
  }

  # Cloned into the sandbox for each run. This opens a path to this repository
  # even when github.com isn't an allowed host. The token stays usable through
  # git, so its permissions decide whether the agent can push.
  resources = var.github_repository == null ? null : [
    {
      github_repository = {
        url = var.github_repository.url

        checkout = var.github_repository.branch == null ? null : {
          branch = { name = var.github_repository.branch }
        }

        # Write-only, like the secrets. Stays null for public repositories.
        authorization_token_wo         = var.repository_token
        authorization_token_wo_version = var.github_repository.token_version
      }
    },
  ]

  # The first run needs the secrets to be in the vault already.
  depends_on = [anthropic_beta_vault_credential.this]
}
