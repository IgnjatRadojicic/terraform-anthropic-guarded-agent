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
