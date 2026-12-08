# Team workspace

Gives a team its own workspace and lets one GitHub repository deploy to it without a stored Anthropic API key. An organization admin applies it, separately from the agents.

```hcl
# Once per organization. Every team shares it.
resource "anthropic_federation_issuer" "github" {
  name       = "github-actions"
  issuer_url = "https://token.actions.githubusercontent.com"
}

module "payments" {
  source  = "IgnjatRadojicic/guarded-agent/anthropic//modules/team-workspace"
  version = "~> 0.1.0"

  name      = "payments"
  issuer_id = anthropic_federation_issuer.github.id

  # From: gh api repos/OWNER/NAME --jq '.id, .owner.id'
  github_repository = { id = "987654", owner_id = "12345" }
}
```

Read [what to set up around it](../../README.md#team-workspace) before you use it.
