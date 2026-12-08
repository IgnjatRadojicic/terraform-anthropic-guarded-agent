# Tests for agents.rego. Run them with: conftest verify --policy policy
#
# Each test starts from a resource that passes, changes one thing and checks the
# exact message. The limits are set here, so editing limits.yaml can't break a test.
package main

limits := {
	"models": ["claude-haiku-5-5"],
	"hosts": ["api.github.com"],
	"max_run_cost_usd": 1,
}

# --- Resources that pass ---

environment := {"config": {"cloud": {"networking": {"limited": {
	"allowed_hosts": ["api.github.com"],
	"allow_mcp_servers": false,
	"allow_package_managers": false,
}}}}}

agent := {"model": {"id": "claude-haiku-5-5"}, "mcp_servers": null, "multiagent": null}

credential := {"auth": {"environment_variable": {"networking": {"limited": {"allowed_hosts": ["api.github.com"]}}}}}

deployment := {
	"budget": {"limit": {"max_list_cost": {"amount": "100", "currency": "USD"}}},
	"schedule": null,
}

# --- Helpers ---

# A plan with one resource, called "x".
plan(type, after) := {"resource_changes": [{
	"address": "x",
	"mode": "managed",
	"type": type,
	"change": {"after": after},
}]}

# What the policy says about that plan.
problems(type, after) := result if {
	result := deny with input as plan(type, after) with data.limits as limits
}

with_network(settings) := object.union(environment, {"config": {"cloud": {"networking": {"limited": settings}}}})

with_cap(cap) := object.union(deployment, {"budget": {"limit": {"max_list_cost": cap}}})

with_cron(expression) := object.union(deployment, {"schedule": {"cron": {"expression": expression}}})

# --- Safe resources ---

test_safe_resources_pass if {
	problems("anthropic_beta_environment", environment) == set()
	problems("anthropic_beta_agent", agent) == set()
	problems("anthropic_beta_vault_credential", credential) == set()
	problems("anthropic_beta_deployment", deployment) == set()
}

test_other_resources_are_ignored if problems("aws_s3_bucket", {"bucket": "logs"}) == set()

test_deleting_is_allowed if problems("anthropic_beta_environment", null) == set()

# --- Rule 1: network ---

test_unrestricted_network_is_rejected if {
	open := {"config": {"cloud": {"networking": {"limited": null, "unrestricted": {}}}}}
	"x: the sandbox network must be limited" in problems("anthropic_beta_environment", open)
}

test_missing_network_is_rejected if {
	"x: the sandbox network must be limited" in problems("anthropic_beta_environment", {})
}

# --- Rule 2: models ---

test_other_model_is_rejected if {
	changed := object.union(agent, {"model": {"id": "claude-fable-5-2"}})
	problems("anthropic_beta_agent", changed) == {"x: model claude-fable-5-2 is not approved"}
}

test_unknown_model_is_rejected if {
	problems("anthropic_beta_agent", json.remove(agent, ["model"])) == {"x: model (unknown) is not approved"}
}

# --- Rule 3: hosts ---

test_other_host_is_rejected if {
	hosts := {"allowed_hosts": ["api.github.com", "evil.example.com"]}
	secret := {"auth": {"environment_variable": {"networking": {"limited": hosts}}}}
	expected := {"x: host evil.example.com is not approved"}

	problems("anthropic_beta_environment", with_network(hosts)) == expected
	problems("anthropic_beta_vault_credential", secret) == expected
}

test_missing_hosts_are_rejected if {
	expected := {"x: it must list its allowed hosts"}

	problems("anthropic_beta_environment", with_network({"allowed_hosts": null})) == expected
	problems("anthropic_beta_vault_credential", {}) == expected
}

# --- Rule 4: spending cap ---

test_cap_within_the_limit_passes if {
	every amount in ["1", "99", "100"] {
		problems("anthropic_beta_deployment", with_cap({"amount": amount})) == set()
	}
}

test_bad_cap_is_rejected if {
	every cap in [
		null,
		{"amount": "101"},
		{"amount": "0"},
		{"amount": "-5"},
		{"amount": "abc"},
		{"amount": null},
		{"currency": "EUR"},
	] {
		problems("anthropic_beta_deployment", with_cap(cap)) == {"x: it must have a spending cap within max_run_cost_usd"}
	}
}

test_missing_cap_is_rejected if {
	every after in [{"schedule": null}, {"schedule": null, "budget": null}] {
		problems("anthropic_beta_deployment", after) == {"x: it must have a spending cap within max_run_cost_usd"}
	}
}

# Without rounding, 9.69 * 100 is just under 969 and a correct cap is rejected.
test_cap_equal_to_a_decimal_limit_passes if {
	result := deny with input as plan("anthropic_beta_deployment", with_cap({"amount": "969"}))
		with data.limits as object.union(limits, {"max_run_cost_usd": 9.69})
	result == set()
}

# --- Rule 5: schedule ---

test_daily_or_slower_schedule_passes if {
	every cron in ["0 9 * * *", "0 9 * * 1", "0 9 * * 1-5", "30 14 1 * *"] {
		problems("anthropic_beta_deployment", with_cron(cron)) == set()
	}
}

test_frequent_schedule_is_rejected if {
	every cron in ["* * * * *", "0 * * * *", "* 9 * * *", "*/5 9 * * *", "0 9,17 * * *", "0 9-17 * * *", "@hourly", "", null] {
		problems("anthropic_beta_deployment", with_cron(cron)) == {"x: its schedule may run at most once a day"}
	}
}

test_unknown_schedule_is_rejected if {
	problems("anthropic_beta_deployment", {"budget": deployment.budget}) == {"x: its schedule may run at most once a day"}
}

# --- Rule 6: extra connections ---

test_empty_mcp_list_passes if {
	problems("anthropic_beta_agent", object.union(agent, {"mcp_servers": []})) == set()
}

test_mcp_server_is_rejected if {
	changed := object.union(agent, {"mcp_servers": [{"url": {"name": "mail"}}]})
	problems("anthropic_beta_agent", changed) == {"x: MCP servers are not allowed"}
}

test_unknown_mcp_servers_are_rejected if {
	problems("anthropic_beta_agent", json.remove(agent, ["mcp_servers"])) == {"x: MCP servers are not allowed"}
}

test_network_switches_must_be_false if {
	every setting in ["allow_mcp_servers", "allow_package_managers"] {
		expected := {sprintf("x: %s must be set to false", [setting])}
		left_out := json.remove(environment, [sprintf("config/cloud/networking/limited/%s", [setting])])

		problems("anthropic_beta_environment", with_network({setting: true})) == expected
		problems("anthropic_beta_environment", left_out) == expected
	}
}

# --- Rule 8: parts from this plan ---

# A plan with an existing sandbox and a deployment that uses it.
with_sandbox(deployment_after) := {"resource_changes": [
	{"address": "sandbox", "mode": "managed", "type": "anthropic_beta_environment", "change": {"after": object.union(environment, {"id": "env_planned"})}},
	{"address": "x", "mode": "managed", "type": "anthropic_beta_deployment", "change": {"after": deployment_after}},
]}

test_new_parts_pass if {
	# Their IDs aren't known yet, so they are left out of the plan.
	problems("anthropic_beta_deployment", deployment) == set()
}

test_existing_part_in_this_plan_passes if {
	result := deny with input as with_sandbox(object.union(deployment, {"environment_id": "env_planned"}))
		with data.limits as limits
	result == set()
}

test_parts_from_outside_this_plan_are_rejected if {
	changed := object.union(deployment, {
		"environment_id": "env_handmade",
		"agent": {"agent": {"id": "agent_handmade", "version": 1}},
		"vault_ids": ["vlt_handmade"],
	})
	problems("anthropic_beta_deployment", changed) == {
		"x: env_handmade is not in this plan, so the policy can't check it",
		"x: agent_handmade is not in this plan, so the policy can't check it",
		"x: vlt_handmade is not in this plan, so the policy can't check it",
	}
}

test_deleted_part_does_not_count if {
	plan_with_deleted := {"resource_changes": [
		{"address": "old", "mode": "managed", "type": "anthropic_beta_environment", "change": {"before": {"id": "env_old"}, "after": null}},
		{"address": "x", "mode": "managed", "type": "anthropic_beta_deployment", "change": {"after": object.union(deployment, {"environment_id": "env_old"})}},
	]}
	result := deny with input as plan_with_deleted with data.limits as limits
	result == {"x: env_old is not in this plan, so the policy can't check it"}
}

# --- Rule 9: advisors and helper agents ---

test_helpers_are_rejected if {
	every multiagent in [
		{"multiagent_20261001": {"advisor": {"enabled": {"model": "claude-fable-5-2"}}}},
		{"coordinator": {"agents": [{"agent": {"id": "agent_handmade"}}]}},
	] {
		changed := object.union(agent, {"multiagent": multiagent})
		problems("anthropic_beta_agent", changed) == {"x: advisors and helper agents are not allowed"}
	}
}

test_unknown_helpers_are_rejected if {
	problems("anthropic_beta_agent", json.remove(agent, ["multiagent"])) == {"x: advisors and helper agents are not allowed"}
}

# --- Rule 10: known types ---

test_unknown_anthropic_type_is_rejected if {
	bedrock := {"model": {"id": "us.anthropic.claude-fable-5-2"}}
	problems("anthropic_beta_bedrock_agent", bedrock) == {"x: the policy doesn't check anthropic_beta_bedrock_agent yet, so it is not allowed"}
}

test_type_is_found_by_provider_too if {
	renamed := {"resource_changes": [{
		"address": "x",
		"mode": "managed",
		"type": "claude_agent",
		"provider_name": "registry.terraform.io/anthropics/anthropic",
		"change": {"after": {}},
	}]}
	result := deny with input as renamed with data.limits as limits
	result == {"x: the policy doesn't check claude_agent yet, so it is not allowed"}
}

test_team_workspace_types_pass if {
	every type in ["anthropic_workspace", "anthropic_service_account", "anthropic_federation_issuer", "anthropic_federation_rule"] {
		problems(type, {"name": "payments"}) == set()
	}
}

# --- Rule 7: the input ---

test_input_that_is_not_a_plan_is_rejected if {
	every file in [{}, {"resource_changes": null}, {"limits": limits}] {
		result := deny with input as file with data.limits as limits
		result == {"this is not a Terraform plan in JSON"}
	}
}

# --- A forgotten limits file ---

test_nothing_is_approved_without_limits if {
	every type, after in {
		"anthropic_beta_agent": agent,
		"anthropic_beta_environment": environment,
		"anthropic_beta_vault_credential": credential,
		"anthropic_beta_deployment": deployment,
	} {
		result := deny with input as plan(type, after) with data.limits as {}
		count(result) == 1
	}
}
