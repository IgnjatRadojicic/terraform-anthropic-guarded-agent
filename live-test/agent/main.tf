# Step 2 of the live test: GitHub Actions creates this agent and deletes it again
# in the same run. The agent never runs, so it costs nothing.

terraform {
  required_version = ">= 1.11"

  required_providers {
    anthropic = {
      source  = "anthropics/anthropic"
      version = "0.1.0"
    }
  }
}

# Uses the login that the workflow sets up. It stops if that login belongs to
# another workspace.
provider "anthropic" {
  organization_id = var.organization_id
  workspace_id    = var.workspace_id
}

variable "organization_id" {
  type = string
}

variable "workspace_id" {
  type = string
}

variable "max_run_cost_usd" {
  description = "The workflow also plans with a cap that is too high, to see the policy reject it."
  type        = number
  default     = 0.05
}

module "agent" {
  source = "../.."

  name                = "live-test"
  model               = "claude-haiku-5-5"
  system_prompt       = "You are a test agent."
  task                = "Say hello."
  allowed_hosts       = ["api.github.com"]
  max_run_cost_usd    = var.max_run_cost_usd
  deletion_protection = false
}
