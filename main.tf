locals {
  # Makes it easy to spot agents that were not created by this module.
  metadata = {
    managed_by = "terraform-anthropic-guarded-agent"
  }
}

# The template for the sandbox. Every run gets a fresh container made from it.
resource "anthropic_beta_environment" "this" {
  name                = var.name
  description         = "Restricted sandbox for the ${var.name} agent."
  metadata            = local.metadata
  deletion_protection = var.deletion_protection

  config = {
    cloud = {
      networking = {
        # There is deliberately no input that switches this to unrestricted.
        limited = {
          allowed_hosts          = sort(var.allowed_hosts)
          allow_package_managers = false
          allow_mcp_servers      = false
        }
      }
    }
  }
}

resource "anthropic_beta_agent" "this" {
  name                = var.name
  system              = var.system_prompt
  metadata            = local.metadata
  deletion_protection = var.deletion_protection

  # Terraform keeps a value that someone changed by hand when a setting is left
  # out, so these are set even where they match the default.
  model = {
    id     = var.model
    speed  = "standard"
    effort = var.effort
  }

  execution_identity = { service_account = {} }

  tools = [
    {
      agent_toolset_20260401 = {
        # Everything starts switched off, including web search and web fetch.
        # "auto" makes Anthropic check each call before it runs. Risky calls are
        # denied, and unclear ones pause the run until someone approves them.
        default_config = {
          enabled           = false
          permission_policy = "auto"
        }

        # Repeated on each tool so that it shows in the plan, where a policy can check it.
        configs = [
          { bash = { enabled = true, permission_policy = "auto" } },
          { read = { enabled = true, permission_policy = "auto" } },
          { write = { enabled = true, permission_policy = "auto" } },
          { edit = { enabled = true, permission_policy = "auto" } },
          { glob = { enabled = true, permission_policy = "auto" } },
          { grep = { enabled = true, permission_policy = "auto" } },
        ]
      }
    },
  ]
}
