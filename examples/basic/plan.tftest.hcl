# Makes a plan with a fake provider, so the policy can check it without a login.

mock_provider "anthropic" {}

variables {
  organization_id = "example"
  repository_url  = "https://github.com/example/infra"
  github_token    = "not-a-real-token"
}

run "plan" {
  command = plan
}
