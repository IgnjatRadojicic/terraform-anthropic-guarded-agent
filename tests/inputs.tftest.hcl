# Checks that unsafe or broken input is rejected. Everything is mocked, so no
# account is needed.

mock_provider "anthropic" {}

variables {
  name             = "terraform-reviewer"
  model            = "claude-opus-5-5"
  system_prompt    = "You review Terraform."
  task             = "Review the repository."
  max_run_cost_usd = 0.5
}

run "rejects_name_with_spaces" {
  command = plan

  variables {
    name = "Bad Name"
  }

  expect_failures = [var.name]
}

run "rejects_other_vendors_models" {
  command = plan

  variables {
    model = "gpt-4"
  }

  expect_failures = [var.model]
}

run "rejects_unknown_effort" {
  command = plan

  variables {
    effort = "extreme"
  }

  expect_failures = [var.effort]
}

run "rejects_empty_system_prompt" {
  command = plan

  variables {
    system_prompt = " "
  }

  expect_failures = [var.system_prompt]
}

run "rejects_empty_task" {
  command = plan

  variables {
    task = ""
  }

  expect_failures = [var.task]
}

run "rejects_every_host" {
  command = plan

  variables {
    allowed_hosts = ["*"]
  }

  expect_failures = [var.allowed_hosts]
}

run "rejects_wildcard_host" {
  command = plan

  variables {
    allowed_hosts = ["*.github.com"]
  }

  expect_failures = [var.allowed_hosts]
}

run "rejects_ip_address" {
  command = plan

  variables {
    allowed_hosts = ["10.0.0.1"]
  }

  expect_failures = [var.allowed_hosts]
}

run "rejects_url_as_host" {
  command = plan

  variables {
    allowed_hosts = ["https://api.github.com"]
  }

  expect_failures = [var.allowed_hosts]
}

run "rejects_token_in_repository_url" {
  command = plan

  variables {
    github_repository = { url = "https://token@github.com/example/infra" }
  }

  expect_failures = [var.github_repository]
}

run "rejects_repository_token_without_repository" {
  command = plan

  variables {
    repository_token = "fake-token"
  }

  expect_failures = [var.repository_token]
}

run "rejects_system_variable_as_secret_name" {
  command = plan

  variables {
    allowed_hosts = ["api.github.com"]
    secrets       = { HTTPS_PROXY = { allowed_hosts = ["api.github.com"] } }
    secret_values = { HTTPS_PROXY = "fake-value" }
  }

  expect_failures = [var.secrets]
}

run "rejects_secret_on_unlisted_host" {
  command = plan

  variables {
    allowed_hosts = ["api.github.com"]
    secrets       = { GITHUB_TOKEN = { allowed_hosts = ["evil.example.com"] } }
    secret_values = { GITHUB_TOKEN = "fake-value" }
  }

  expect_failures = [var.secrets]
}

run "rejects_secret_without_hosts" {
  command = plan

  variables {
    allowed_hosts = ["api.github.com"]
    secrets       = { GITHUB_TOKEN = { allowed_hosts = [] } }
    secret_values = { GITHUB_TOKEN = "fake-value" }
  }

  expect_failures = [var.secrets]
}

run "rejects_secret_without_value" {
  command = plan

  variables {
    allowed_hosts = ["api.github.com"]
    secrets       = { GITHUB_TOKEN = { allowed_hosts = ["api.github.com"] } }
  }

  expect_failures = [var.secret_values]
}

run "rejects_value_without_secret" {
  command = plan

  variables {
    secret_values = { GITHUB_TOKEN = "fake-value" }
  }

  expect_failures = [var.secret_values]
}

run "rejects_zero_budget" {
  command = plan

  variables {
    max_run_cost_usd = 0
  }

  expect_failures = [var.max_run_cost_usd]
}

run "rejects_fraction_of_a_cent" {
  command = plan

  variables {
    max_run_cost_usd = 0.005
  }

  expect_failures = [var.max_run_cost_usd]
}

run "rejects_cron_shortcut" {
  command = plan

  variables {
    schedule = { cron = "@daily" }
  }

  expect_failures = [var.schedule]
}
