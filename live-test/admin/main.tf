# Step 1 of the live test: lets this repository's main branch deploy to a test
# workspace. An admin applies it once from a laptop, after signing in with:
#
#   ant auth login --profile admin --scope org:admin

terraform {
  required_version = ">= 1.11"

  required_providers {
    anthropic = {
      source  = "anthropics/anthropic"
      version = "0.1.0"
    }
  }
}

provider "anthropic" {
  organization_id = var.organization_id
  profile         = "admin"
}

variable "organization_id" {
  description = "Shown by `ant auth status`."
  type        = string
}

resource "anthropic_federation_issuer" "github" {
  name                = "github-actions"
  issuer_url          = "https://token.actions.githubusercontent.com"
  deletion_protection = false
}

module "workspace" {
  source = "../../modules/team-workspace"

  name                = "live-test"
  issuer_id           = anthropic_federation_issuer.github.id
  deletion_protection = false

  # IgnjatRadojicic/terraform-anthropic-guarded-agent
  github_repository = { id = "1486301044", owner_id = "96450630" }
}

# The workflow needs these. None of them is a secret.
output "workspace_id" {
  value = module.workspace.workspace_id
}

output "service_account_id" {
  value = module.workspace.service_account_id
}

output "federation_rule_id" {
  value = module.workspace.federation_rule_id
}
