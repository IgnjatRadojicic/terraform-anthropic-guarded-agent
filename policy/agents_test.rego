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

agent := {"model": {"id": "claude-haiku-5-5"}, "mcp_servers": null}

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
	problems("anthropic_beta_agent", {"mcp_servers": null}) == {"x: model (unknown) is not approved"}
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
	problems("anthropic_beta_agent", {"model": agent.model}) == {"x: MCP servers are not allowed"}
}

test_network_switches_must_be_false if {
	every setting in ["allow_mcp_servers", "allow_package_managers"] {
		expected := {sprintf("x: %s must be set to false", [setting])}
		left_out := json.remove(environment, [sprintf("config/cloud/networking/limited/%s", [setting])])

		problems("anthropic_beta_environment", with_network({setting: true})) == expected
		problems("anthropic_beta_environment", left_out) == expected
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
