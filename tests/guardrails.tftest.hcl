# Checks what the module creates. Everything is mocked, so no account is needed.

mock_provider "anthropic" {}

variables {
  name             = "terraform-reviewer"
  model            = "claude-opus-5-5"
  system_prompt    = "You review Terraform."
  task             = "Review the repository."
  max_run_cost_usd = 0.29
}

run "minimal_setup_is_locked_down" {
  command = plan

  assert {
    condition     = length(anthropic_beta_environment.this.config.cloud.networking.limited.allowed_hosts) == 0
    error_message = "With no allowed_hosts, the sandbox must not reach any host."
  }

  assert {
    condition     = anthropic_beta_environment.this.config.cloud.networking.unrestricted == null
    error_message = "The network must never be unrestricted."
  }

  assert {
    condition = (
      anthropic_beta_environment.this.config.cloud.networking.limited.allow_package_managers == false &&
      anthropic_beta_environment.this.config.cloud.networking.limited.allow_mcp_servers == false
    )
    error_message = "Package registries and MCP servers must be off."
  }

  assert {
    condition     = anthropic_beta_deployment.this.budget.limit.max_list_cost.amount == "29"
    error_message = "0.29 dollars must become a cap of 29 cents."
  }

  assert {
    condition     = anthropic_beta_deployment.this.schedule == null
    error_message = "Without a schedule, the agent must not run by itself."
  }

  assert {
    condition     = length(anthropic_beta_vault.this) == 0
    error_message = "Without secrets, there must be no vault."
  }

  assert {
    condition = alltrue([
      anthropic_beta_agent.this.deletion_protection,
      anthropic_beta_environment.this.deletion_protection,
    ])
    error_message = "Deletion protection must be on by default."
  }
}

run "only_six_tools_are_on_and_each_call_is_checked" {
  command = plan

  assert {
    condition     = anthropic_beta_agent.this.tools[0].agent_toolset_20260401.default_config.enabled == false
    error_message = "Tools must be off unless they are listed."
  }

  assert {
    condition = toset(flatten([
      for config in anthropic_beta_agent.this.tools[0].agent_toolset_20260401.configs :
      [for tool, settings in config : tool if try(settings.enabled, false)]
    ])) == toset(["bash", "read", "write", "edit", "glob", "grep"])
    error_message = "Only bash, read, write, edit, glob and grep may be on."
  }

  assert {
    condition = alltrue(flatten([
      for config in anthropic_beta_agent.this.tools[0].agent_toolset_20260401.configs :
      [for tool, settings in config : settings.permission_policy == "auto" if settings != null]
    ]))
    error_message = "Every tool must use the auto permission policy."
  }
}

run "settings_changed_by_hand_are_undone" {
  command = plan

  variables {
    effort = "low"
  }

  assert {
    condition = (
      anthropic_beta_agent.this.model.speed == "standard" &&
      anthropic_beta_agent.this.model.effort == "low" &&
      anthropic_beta_agent.this.execution_identity.service_account != null
    )
    error_message = "Speed, effort and identity must be set, or Terraform keeps a value changed by hand."
  }
}

run "secrets_only_work_in_headers_on_their_own_hosts" {
  command = plan

  variables {
    allowed_hosts = ["api.github.com", "example.com"]
    secrets       = { GITHUB_TOKEN = { allowed_hosts = ["api.github.com"] } }
    secret_values = { GITHUB_TOKEN = "fake-value" }
  }

  assert {
    condition     = anthropic_beta_vault_credential.this["GITHUB_TOKEN"].auth.environment_variable.networking.limited.allowed_hosts == tolist(["api.github.com"])
    error_message = "The secret must only work on its own hosts."
  }

  assert {
    condition = (
      anthropic_beta_vault_credential.this["GITHUB_TOKEN"].auth.environment_variable.injection_location.header == true &&
      anthropic_beta_vault_credential.this["GITHUB_TOKEN"].auth.environment_variable.injection_location.body == false
    )
    error_message = "The secret must only be added to headers."
  }

  assert {
    condition     = anthropic_beta_vault.this[0].deletion_protection
    error_message = "Deletion protection must be on by default for the vault."
  }
}

run "full_setup_applies" {
  command = apply

  variables {
    allowed_hosts     = ["api.github.com"]
    secrets           = { GITHUB_TOKEN = { allowed_hosts = ["api.github.com"] } }
    secret_values     = { GITHUB_TOKEN = "fake-value" }
    github_repository = { url = "https://github.com/example/infra", branch = "main" }
    repository_token  = "fake-token"
    schedule          = { cron = "0 9 * * 1" }
  }

  assert {
    condition = (
      anthropic_beta_deployment.this.environment_id == anthropic_beta_environment.this.id &&
      anthropic_beta_deployment.this.agent.agent.id == anthropic_beta_agent.this.id &&
      anthropic_beta_deployment.this.agent.agent.version == anthropic_beta_agent.this.version
    )
    error_message = "The deployment must use this module's sandbox and the agent's current version."
  }

  assert {
    condition     = anthropic_beta_deployment.this.vault_ids == tolist([output.vault_id])
    error_message = "The deployment must use the vault."
  }

  assert {
    condition     = anthropic_beta_deployment.this.schedule.cron.timezone == "UTC"
    error_message = "The timezone must default to UTC."
  }
}
