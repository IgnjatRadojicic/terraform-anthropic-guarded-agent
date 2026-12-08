# Rejects unsafe Claude agents in a Terraform plan, whoever wrote the code.
#
# Each check is a small "is this safe?" helper, and a rule denies whatever isn't
# proven safe. In Rego a missing value can switch a rule off, so the helpers make
# sure that missing means unsafe.
package main

# Everything that will exist after the plan is applied.
resources contains r if {
	some r in input.resource_changes
	r.mode == "managed"
	r.change.after != null
}

# Rule 1: a sandbox's network must be limited.
deny contains msg if {
	some r in resources
	r.type == "anthropic_beta_environment"
	not network_is_limited(r)
	msg := sprintf("%s: the sandbox network must be limited", [r.address])
}

network_is_limited(r) if is_object(r.change.after.config.cloud.networking.limited)

# Rule 2: an agent may only use an approved model.
deny contains msg if {
	some r in resources
	r.type == "anthropic_beta_agent"
	model := object.get(r.change.after, ["model", "id"], "(unknown)")
	not model_is_approved(model)
	msg := sprintf("%s: model %v is not approved", [r.address, model])
}

model_is_approved(model) if model in data.limits.models

# Rule 3: sandboxes and secrets may only be used with approved hosts.
deny contains msg if {
	some r in resources
	some host in requested_hosts(r)
	not host_is_approved(host)
	msg := sprintf("%s: host %v is not approved", [r.address, host])
}

deny contains msg if {
	some r in resources
	r.type in {"anthropic_beta_environment", "anthropic_beta_vault_credential"}
	not hosts_are_listed(r)
	msg := sprintf("%s: it must list its allowed hosts", [r.address])
}

requested_hosts(r) := r.change.after.config.cloud.networking.limited.allowed_hosts if {
	r.type == "anthropic_beta_environment"
}

requested_hosts(r) := r.change.after.auth.environment_variable.networking.limited.allowed_hosts if {
	r.type == "anthropic_beta_vault_credential"
}

host_is_approved(host) if host in data.limits.hosts

hosts_are_listed(r) if is_array(requested_hosts(r))

# Rule 4: every deployment must have a spending cap, no higher than the company's limit.
deny contains msg if {
	some r in resources
	r.type == "anthropic_beta_deployment"
	not spending_is_capped(r)
	msg := sprintf("%s: it must have a spending cap within max_run_cost_usd", [r.address])
}

# The plan holds the cap as text, in cents: "100" is one dollar.
spending_is_capped(r) if {
	cap := r.change.after.budget.limit.max_list_cost
	cap.currency == "USD"
	cents := to_number(cap.amount)
	cents > 0
	cents <= round(data.limits.max_run_cost_usd * 100)
}

# Rule 5: a deployment may start by itself at most once a day.
deny contains msg if {
	some r in resources
	r.type == "anthropic_beta_deployment"
	not runs_at_most_daily(r)
	msg := sprintf("%s: its schedule may run at most once a day", [r.address])
}

# No schedule: runs only start by hand.
runs_at_most_daily(r) if r.change.after.schedule == null

# One fixed minute and one fixed hour, such as "0 9 * * 1". The last three fields
# only choose the days.
runs_at_most_daily(r) if regex.match(`^\d+ \d+ \S+ \S+ \S+$`, r.change.after.schedule.cron.expression)

# Rule 6: no MCP servers, and no switches that open more than the approved hosts.
deny contains msg if {
	some r in resources
	r.type == "anthropic_beta_agent"
	not has_no_mcp_servers(r)
	msg := sprintf("%s: MCP servers are not allowed", [r.address])
}

deny contains msg if {
	some r in resources
	r.type == "anthropic_beta_environment"
	some setting in {"allow_mcp_servers", "allow_package_managers"}
	not is_switched_off(r, setting)
	msg := sprintf("%s: %s must be set to false", [r.address, setting])
}

has_no_mcp_servers(r) if r.change.after.mcp_servers == null

has_no_mcp_servers(r) if r.change.after.mcp_servers == []

# Leaving a setting out isn't enough. Terraform could then keep a value that
# someone changed by hand.
is_switched_off(r, setting) if r.change.after.config.cloud.networking.limited[setting] == false

# Rule 7: the input must be a Terraform plan. Anything else has no resources to
# check, so every rule above would pass.
deny contains "this is not a Terraform plan in JSON" if not is_plan

is_plan if is_array(input.resource_changes)

# Rule 8: a deployment may only use agents, sandboxes and vaults from this plan,
# where the rules above can check them.
deny contains msg if {
	some r in resources
	r.type == "anthropic_beta_deployment"
	some id in used_ids(r)
	not id in planned_ids
	msg := sprintf("%s: %s is not in this plan, so the policy can't check it", [r.address, id])
}

# Only IDs that are already known. A new resource gets its ID during apply, so an
# unknown ID belongs to something this plan creates.
used_ids(r) := {id |
	some id in array.concat(
		[object.get(r.change.after, "environment_id", null), object.get(r.change.after, ["agent", "agent", "id"], null)],
		list_or_empty(object.get(r.change.after, "vault_ids", null)),
	)
	is_string(id)
}

list_or_empty(x) := x if is_array(x)

list_or_empty(x) := [] if not is_array(x)

planned_ids contains r.change.after.id if {
	some r in resources
	r.type in {"anthropic_beta_agent", "anthropic_beta_environment", "anthropic_beta_vault"}
	is_string(r.change.after.id)
}

# Rule 9: no advisors or helper agents, which could use other models and tools.
deny contains msg if {
	some r in resources
	r.type == "anthropic_beta_agent"
	not has_no_helpers(r)
	msg := sprintf("%s: advisors and helper agents are not allowed", [r.address])
}

has_no_helpers(r) if r.change.after.multiagent == null

# Rule 10: only Anthropic resources that this policy knows. A new kind of agent
# would otherwise pass every rule above unchecked.
deny contains msg if {
	some r in resources
	is_anthropic(r)
	not r.type in known_types
	msg := sprintf("%s: the policy doesn't check %s yet, so it is not allowed", [r.address, r.type])
}

is_anthropic(r) if startswith(r.type, "anthropic_")

is_anthropic(r) if r.provider_name == "registry.terraform.io/anthropics/anthropic"

known_types := {
	# Checked by the rules above.
	"anthropic_beta_agent",
	"anthropic_beta_environment",
	"anthropic_beta_vault",
	"anthropic_beta_vault_credential",
	"anthropic_beta_deployment",
	# Made by the team-workspace submodule, or limit spending. They don't run agents.
	"anthropic_workspace",
	"anthropic_workspace_member",
	"anthropic_service_account",
	"anthropic_workspace_service_account",
	"anthropic_federation_issuer",
	"anthropic_federation_rule",
	"anthropic_federation_rule_workspace",
	"anthropic_beta_spend_limit",
}
