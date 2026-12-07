# Guarded Claude agents for Terraform

Run Claude agents with limits on what they can reach, which secrets they can use and how much they can spend.

> **Status: in development.** The agent module has been tested with a real account. See [what we found](docs/findings.md). The policy and the `team-workspace` submodule are still to come.

This is a community module. It is not made or supported by Anthropic. It builds on Anthropic's official [`anthropics/anthropic`](https://registry.terraform.io/providers/anthropics/anthropic/latest/docs) provider, which is in public beta.

## Why

An agent decides what to do while it runs, and the content it reads can influence it. A hidden instruction in a README or a web page could try to make it leak data. You can't review every command in advance, so this module limits the damage if something goes wrong.

It is meant for small teams that use GitHub Actions and don't have a dedicated AI platform team.

## What it creates

| Piece | Purpose |
|---|---|
| Agent | The model, instructions and tools |
| Environment | The template for the sandbox the agent works in, hosted by Anthropic |
| Vault | Secrets the agent can use through a placeholder |
| Deployment | The task, the spending cap and an optional schedule |

A submodule, `modules/team-workspace`, will create a team's workspace, its members and a GitHub Actions login that needs no stored Anthropic API key.

The two are separate because the provider can't create a workspace and the agents inside it in one apply. They also need different credentials.

## Usage

Input names may change before the first release.

```hcl
module "reviewer" {
  source = "github.com/IgnjatRadojicic/terraform-anthropic-guarded-agent"

  name          = "terraform-reviewer"
  model         = "claude-opus-5-5"
  system_prompt = file("${path.module}/prompts/reviewer.md")
  task          = "Review the Terraform in this repository and open an issue with your findings."

  github_repository = { url = "https://github.com/example/infra" }
  allowed_hosts     = ["api.github.com"]
  max_run_cost_usd  = 1

  secrets       = { GITHUB_TOKEN = { allowed_hosts = ["api.github.com"] } }
  secret_values = { GITHUB_TOKEN = var.github_token }

  schedule = {
    cron     = "0 9 * * 1"
    timezone = "Europe/Belgrade"
  }
}

variable "github_token" {
  type      = string
  sensitive = true
  ephemeral = true
}
```

Give every token the least access that works. Terraform can't see what a token is allowed to do, so that limit is set where you create it. For a private repository, also set `repository_token`. The agent can use that token through git for the whole run, so keep it read-only unless you want the agent to push.

## Guardrails

**Set by the module**

- The sandbox can only reach the hosts you list, plus the one repository you attach.
- Every run started by the deployment has a spending cap.
- Each secret works only on the hosts you name, and its value is never stored in Terraform state.
- Only six tools are on: running commands, and reading, writing, editing, finding and searching files. Web search and web fetch are off.
- Anthropic checks each tool call before it runs. It can deny a call, or pause the run until someone approves it. Treat this as an extra check. In our tests it allowed every call, and the network and token limits did the blocking.

**Set by your policy**

A module only protects the people who use it. An [OPA](https://www.openpolicyagent.org/) policy will check the whole Terraform plan, including resources written without this module, against your own limits for models, hosts and cost.

## What it does not protect against

- **An allowed host is still a way out.** If the agent can reach `api.github.com`, it could post data there.
- **The cap is per run, and not exact.** A frequent schedule can still add up. A run stops after the step that reaches the cap, so it can go over by about one step.
- **A token that can write.** Terraform can't see a token's permissions. If `repository_token` can write, the agent can push.
- **The agent can be wrong.** Guardrails limit harm, not bad advice.
- **Runs started outside Terraform.** Someone with developer access to the workspace can start the agent through the API with a different environment and no cap. Keep that access small.
- **Plain text in state.** System prompts are stored in Terraform state and plans. Keep both private.
- **Old runs.** Destroying the module doesn't delete the history of past runs at Anthropic.

## What a run costs

You pay for tokens and run time when the agent runs, not when you apply. Reviewing this small repository once with Claude Opus 5.5 cost $0.33. Short test runs with Claude Haiku 5.5 cost less than a cent each. Larger repositories cost more, so start with a manual run before you add a schedule.

## Requirements

- Terraform 1.11 or later
- `anthropics/anthropic` provider 0.1.x
- A Claude Console organization, with admin access for the `team-workspace` submodule

## Roadmap

- [x] Guarded agent module with mocked tests
- [ ] `team-workspace` submodule
- [ ] OPA policy with its own tests
- [ ] Examples
- [x] First real deployment, with findings written up
- [ ] 0.1.0 release
