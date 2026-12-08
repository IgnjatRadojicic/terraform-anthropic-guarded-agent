# Checks what the module creates and which inputs it rejects. Everything is
# mocked, so no account is needed.

mock_provider "anthropic" {}

variables {
  name              = "payments"
  github_repository = { id = "987654", owner_id = "12345" }
  issuer_id         = "fdis_example"
}

run "minimal_setup_is_locked_down" {
  command = plan

  assert {
    condition     = length(anthropic_workspace_member.this) == 0
    error_message = "Nobody is added to the workspace unless they are listed."
  }

  assert {
    condition = (
      anthropic_workspace.this.deletion_protection &&
      anthropic_service_account.deploy.deletion_protection &&
      anthropic_federation_rule.deploy.deletion_protection
    )
    error_message = "Deletion protection must be on by default."
  }

  assert {
    condition = (
      anthropic_service_account.deploy.organization_role == "developer" &&
      anthropic_workspace_service_account.deploy.workspace_role == "workspace_developer"
    )
    error_message = "The pipeline must not be an admin."
  }
}

run "only_the_deploy_branch_can_log_in" {
  command = plan

  assert {
    condition = anthropic_federation_rule.deploy.match.claims == tomap({
      repository_id       = "987654"
      repository_owner_id = "12345"
      ref                 = "refs/heads/main"
    })
    error_message = "The rule must match one repository, its owner and one branch."
  }

  assert {
    condition     = anthropic_federation_rule.deploy.match.condition == "claims.event_name in [\"push\", \"schedule\"]"
    error_message = "Only pushes and scheduled runs may log in."
  }

  assert {
    condition     = anthropic_federation_rule.deploy.match.audience == "https://api.anthropic.com"
    error_message = "The token must be meant for Anthropic."
  }

  assert {
    condition = (
      anthropic_federation_rule.deploy.oauth_scope == "workspace:developer" &&
      anthropic_federation_rule.deploy.token_lifetime_seconds == 900
    )
    error_message = "A login must be limited to the workspace and to 15 minutes."
  }
}

# Uses a mocked apply, because the IDs aren't known in a plan.
run "login_is_tied_to_this_workspace" {
  command = apply

  variables {
    members = { user_1 = "workspace_developer", user_2 = "workspace_user" }
  }

  assert {
    condition = (
      anthropic_federation_rule.deploy.workspace_id == anthropic_workspace.this.id &&
      anthropic_federation_rule.deploy.applies_to_all_workspaces != true
    )
    error_message = "The login must work in this workspace only."
  }

  assert {
    condition     = anthropic_federation_rule.deploy.target.service_account.service_account_id == anthropic_service_account.deploy.id
    error_message = "The login must act as the pipeline's service account."
  }

  assert {
    condition = (
      anthropic_workspace_member.this["user_1"].workspace_role == "workspace_developer" &&
      anthropic_workspace_member.this["user_2"].workspace_role == "workspace_user"
    )
    error_message = "Each member must get their own role."
  }
}

run "other_branch_can_be_the_deploy_branch" {
  command = plan

  variables {
    github_repository = { id = "987654", owner_id = "12345", branch = "release/prod" }
  }

  assert {
    condition     = anthropic_federation_rule.deploy.match.claims["ref"] == "refs/heads/release/prod"
    error_message = "The rule must use the chosen branch."
  }
}

run "rejects_bad_name" {
  command = plan

  variables {
    name = "Payments Team"
  }

  expect_failures = [var.name]
}

run "rejects_unknown_role" {
  command = plan

  variables {
    members = { user_1 = "admin" }
  }

  expect_failures = [var.members]
}

run "rejects_repository_name_as_id" {
  command = plan

  variables {
    github_repository = { id = "example/infra", owner_id = "12345" }
  }

  expect_failures = [var.github_repository]
}

run "rejects_branch_wildcard" {
  command = plan

  variables {
    github_repository = { id = "987654", owner_id = "12345", branch = "*" }
  }

  expect_failures = [var.github_repository]
}

run "rejects_full_ref_as_branch" {
  command = plan

  variables {
    github_repository = { id = "987654", owner_id = "12345", branch = "refs/heads/main" }
  }

  expect_failures = [var.github_repository]
}
