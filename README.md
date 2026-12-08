# Guarded Claude agents for Terraform

Run Claude agents with limits on what they can reach, which secrets they can use and how much they can spend.

> **Status: early release.** Inputs can still change between minor versions. The agent module, the policy and the `team-workspace` submodule have been tested with a real account. See [what we found](docs/findings.md).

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

A submodule, [`team-workspace`](#team-workspace), creates a team's workspace, its members and a GitHub Actions login that needs no stored Anthropic API key.

The two are separate because the provider can't create a workspace and the agents inside it in one apply. They also need different credentials.

## Usage

```hcl
module "reviewer" {
  source  = "IgnjatRadojicic/guarded-agent/anthropic"
  version = "~> 0.1.0"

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

[`examples/basic`](examples/basic) is a complete version of this.

Give every token the least access that works, and let it expire soon. Terraform can't see what a token is allowed to do, so that limit is set where you create it. For a private repository, also set `repository_token`. The agent can use that token through git for the whole run, so keep it read-only unless you want the agent to push.

## Team workspace

Gives a team its own workspace and lets one GitHub repository deploy to it. An organization admin applies it, separately from the agents:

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

Sign in first with `ant auth login --scope org:admin`. An API key doesn't work for this.

- Only pushes to the deploy branch and its scheduled runs can log in. Pull requests can't.
- A login lasts at most 15 minutes and only works in this workspace. No Anthropic API key is stored in GitHub.
- Anyone who can push to the deploy branch can deploy, so protect it with required reviews.
- Keep Terraform state in a remote backend, so each pipeline run knows what the last one created.
- Terraform only sees what it manages. Check the workspace now and then for agents that it didn't create.
- Set a monthly spend limit for the workspace in the Claude Console. The provider can do it too, but only for organizations with early access.
- Destroying the module archives the workspace and the service account for good.

[`live-test.yml`](.github/workflows/live-test.yml) shows a pipeline that logs in this way and checks the plan with the policy. It deletes the agent at the end because it is a test.

## Guardrails

**Set by the module**

- The sandbox can only reach the hosts you list, plus the one repository you attach.
- Every run started by the deployment has a spending cap.
- Each secret works only on the hosts you name, and its value is never stored in Terraform state.
- The model's speed and effort and the agent's identity are set too, so changing them by hand in the Console is undone at the next apply.
- Only six tools are on: running commands, and reading, writing, editing, finding and searching files. Web search and web fetch are off.
- Anthropic checks each tool call before it runs. It can deny a call, or pause the run until someone approves it. Treat this as an extra check. In our first tests it allowed every call, and the network and token limits did the blocking. Later it denied a command that tried to read a secret back from a host.

**Enforced by the policy**

A module only protects the people who use it. The [policy](#policy) checks the whole Terraform plan, including resources written without this module.

## Policy

The rules are written for [OPA](https://www.openpolicyagent.org/) and run with [Conftest](https://www.conftest.dev/). They reject a plan unless:

1. Every sandbox has a limited network.
2. Every agent uses an approved model.
3. Sandboxes and secrets are only used with approved hosts.
4. Every deployment has a spending cap within your limit.
5. Every schedule runs at most once a day.
6. Agents have no MCP servers, and sandboxes have `allow_mcp_servers` and `allow_package_managers` set to `false`.
7. The file really is a Terraform plan.
8. Deployments only use agents, sandboxes and vaults from the same plan.
9. Agents have no advisors or helper agents, which could use other models and tools.
10. Every Anthropic resource is a type the policy knows how to check.

A value that is missing or not known yet counts as unsafe.

Because of rule 8, an agent and its deployment must be in the same Terraform project. Rule 10 rejects types such as skills and memory stores, because no rule checks them yet. Add a type to `known_types` in `agents.rego` only once a rule covers it.

To use it, copy the [`policy`](policy) folder into your repository and put your own models, hosts and cost in `limits.yaml`. Then check each plan before you apply it:

```shell
terraform plan -out=tfplan
terraform show -json tfplan > plan.json
conftest test plan.json --policy policy --data policy/limits.yaml
```

In GitHub Actions, set `shell: bash` if you pipe Conftest's output anywhere. Otherwise the pipeline can miss a rejected plan.

`plan.json` holds prompts and other values in plain text, so don't commit it or upload it. Protect the `policy` folder with code owners and required reviews. Otherwise the person who breaks a limit can also raise it.

[`tests/unsafe`](tests/unsafe) breaks every rule except 7 on purpose. Never apply it.

## What it does not protect against

- **An allowed host is still a way out.** If the agent can reach `api.github.com`, it could post data there.
- **The cap is per run, and not exact.** Several deployments, or many runs started by hand, can still add up. A run stops after the step that reaches the cap, so it can go over by about one step.
- **A token that can write.** Terraform can't see a token's permissions. If `repository_token` can write, the agent can push.
- **A host that repeats what you send it.** The real secret is added to request headers, and answers come back unfiltered. If the host repeats a header in its answer, the agent can read the secret. `api.github.com` does this with the `Accept` header, so use tokens that expire soon and can do little, such as GitHub App tokens. Anthropic's [security guide](https://platform.claude.com/docs/en/managed-agents/secure-deployment) warns about this too.
- **A hand-made part passed through another resource.** Rule 8 only sees IDs that are known when you plan. An ID passed through another resource, such as `terraform_data`, can stay unknown until apply, and the policy treats an unknown ID as new.
- **Any repository can be attached.** The policy doesn't check which one, and an attached repository is reachable even when `github.com` isn't an approved host.
- **The agent can be wrong.** Guardrails limit harm, not bad advice.
- **Runs started outside Terraform.** Someone with developer access to the workspace can start the agent through the API with a different environment and no cap. Keep that access small.
- **Plain text in state.** System prompts are stored in Terraform state and plans. Keep both private.
- **Old runs.** Destroying the module doesn't delete the history of past runs at Anthropic.

## What a run costs

You pay for tokens and run time when the agent runs, not when you apply. Reviewing this small repository once with Claude Opus 5.5 cost $0.33. Short test runs with Claude Haiku 5.5 cost less than a cent each. Larger repositories cost more, so start with a manual run before you add a schedule.

## Requirements

- Terraform 1.11 or later
- `anthropics/anthropic` provider 0.1.x
- [Conftest](https://www.conftest.dev/install/) to run the policy, tested with 0.71.1
- A Claude Console organization, with admin access for the `team-workspace` submodule

## Similar projects

- [claude-agent-guardrails](https://github.com/agentinfraindex/claude-agent-guardrails): OPA rules that also look for secrets in prompts and for risky tools without human approval
- [terraform-anthropic-governance](https://github.com/cauebraz/terraform-anthropic-governance): workspaces, access and audit settings for a whole organization
- [terraform-anthropic-agent-fleet](https://github.com/petricbranko/terraform-anthropic-agent-fleet): many agents from a folder of YAML files
- [claude-platform-as-code](https://github.com/hkaanturgut/claude-platform-as-code): a complete setup with GitHub Actions and state in Azure
- [Mozilla's anthropic_workloads](https://github.com/mozilla/terraform-modules/tree/main/anthropic_workloads): logins without API keys for workloads

## License

[Apache 2.0](LICENSE). Report security problems as described in [SECURITY.md](SECURITY.md).
