# Makes a plan with a fake provider, so the policy can check it without a login.

mock_provider "anthropic" {}

run "plan" {
  command = plan
}
