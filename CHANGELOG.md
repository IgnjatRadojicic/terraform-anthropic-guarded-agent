# Changelog

Before 1.0.0, a minor version such as 0.2.0 can contain breaking changes.

## 0.1.0 (not released yet)

- Agent module: one Claude agent with a limited network, secrets in a vault, a spending cap for each run and an optional schedule. Its settings are all set, so changes made by hand in the Console are undone at the next apply.
- `team-workspace` submodule: a team's workspace, its members and a GitHub Actions login that needs no stored Anthropic API key.
- Policy: ten OPA rules that reject unsafe agents in any Terraform plan.
- Tested with Terraform 1.11.4 and 1.16.0, and version 0.1.0 of the `anthropics/anthropic` provider.
