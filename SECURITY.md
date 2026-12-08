# Security

## Report a problem

Please don't open a public issue. Use [Report a vulnerability](https://github.com/IgnjatRadojicic/terraform-anthropic-guarded-agent/security/advisories/new) instead, so that only the maintainer sees it.

Say what you did, what happened and what you expected. Don't include real tokens, state files or plans.

This is maintained by one person in their spare time, so there is no promised response time. Only the latest release gets fixes.

## What counts

- A way around a limit that the module says it sets, such as the allowed hosts or the spending cap
- An unsafe plan that the policy accepts, although one of its rules should reject it
- A GitHub Actions run that can log in although the `team-workspace` rule should refuse it
- A secret that ends up in Terraform state or a plan

The README lists [what the module does not protect against](README.md#what-it-does-not-protect-against). Report problems in Claude or the provider [to Anthropic](https://www.anthropic.com/responsible-disclosure-policy).
