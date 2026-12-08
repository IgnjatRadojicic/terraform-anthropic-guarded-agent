# An agent that reviews a repository every Monday and opens an issue with what it
# finds. Each run costs money, up to about the cap.

terraform {
  required_version = ">= 1.11"

  required_providers {
    anthropic = {
      source  = "anthropics/anthropic"
      version = "~> 0.1.0"
    }
  }
}

# Uses your `ant auth login` sign-in.
provider "anthropic" {
  organization_id = var.organization_id
}

variable "organization_id" {
  description = "Shown by `ant auth status`."
  type        = string
}

variable "repository_url" {
  description = "The GitHub repository to review, such as https://github.com/example/infra."
  type        = string
}

variable "github_token" {
  description = "Opens the issue. Only give it read and write access to issues in that one repository."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "repository_token" {
  description = "Only for a private repository. Give it read-only access to the code."
  type        = string
  default     = null
  sensitive   = true
  ephemeral   = true
}

module "reviewer" {
  # Outside this repository, use:
  #   source  = "IgnjatRadojicic/guarded-agent/anthropic"
  #   version = "~> 0.1.0"
  source = "../.."

  name          = "terraform-reviewer"
  model         = "claude-sonnet-5-5"
  system_prompt = "You review Terraform code for security problems. Only report problems you can point to in the code."
  task          = "Review the Terraform in this repository and open one GitHub issue with your findings. Use the API at api.github.com with the GITHUB_TOKEN environment variable."

  allowed_hosts    = ["api.github.com"]
  max_run_cost_usd = 1

  github_repository = { url = var.repository_url }
  repository_token  = var.repository_token

  secrets       = { GITHUB_TOKEN = { allowed_hosts = ["api.github.com"] } }
  secret_values = { GITHUB_TOKEN = var.github_token }

  schedule = {
    cron     = "0 9 * * 1"
    timezone = "Europe/Belgrade"
  }
}

output "deployment_id" {
  description = "Start a run by hand with: ant beta:deployments run --deployment-id ID"
  value       = module.reviewer.deployment_id
}
