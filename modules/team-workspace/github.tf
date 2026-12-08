# Lets GitHub Actions deploy to the workspace without a stored API key.

# The pipeline's own identity, so it doesn't depend on a person's account.
resource "anthropic_service_account" "deploy" {
  name                = "${var.name}-deploy"
  description         = "Deploys the ${var.name} team's agents from GitHub Actions."
  organization_role   = "developer"
  deletion_protection = var.deletion_protection

  # Renaming replaces the account. The old one can't be archived while the rule
  # still uses it.
  lifecycle {
    create_before_destroy = true
  }
}

resource "anthropic_workspace_service_account" "deploy" {
  workspace_id       = anthropic_workspace.this.id
  service_account_id = anthropic_service_account.deploy.id
  workspace_role     = "workspace_developer"
}

# Who may log in as the service account. Everything in "match" must be true.
resource "anthropic_federation_rule" "deploy" {
  name                = "${var.name}-deploy"
  description         = "GitHub Actions on the deploy branch of the ${var.name} team's repository."
  issuer_id           = var.issuer_id
  workspace_id        = anthropic_workspace.this.id
  deletion_protection = var.deletion_protection

  match = {
    audience = "https://api.anthropic.com"

    # IDs, because someone else could take over a name after a rename.
    claims = {
      repository_id       = var.github_repository.id
      repository_owner_id = var.github_repository.owner_id
      ref                 = "refs/heads/${var.github_repository.branch}"
    }

    # "push" deploys and "schedule" checks for changes made by hand. Others, such
    # as "pull_request_target", can also run on the deploy branch but may act on
    # code that nobody has reviewed.
    condition = "claims.event_name in [\"push\", \"schedule\"]"
  }

  target = {
    service_account = {
      service_account_id = anthropic_service_account.deploy.id
    }
  }

  # Enough to manage agents, but not the organization. Each login lasts at most
  # 15 minutes.
  oauth_scope            = "workspace:developer"
  token_lifetime_seconds = 900

  # A login only works once the account is in the workspace.
  depends_on = [anthropic_workspace_service_account.deploy]
}
