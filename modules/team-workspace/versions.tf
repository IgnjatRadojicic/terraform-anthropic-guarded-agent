terraform {
  # The same versions as the agent module.
  required_version = ">= 1.11"

  required_providers {
    anthropic = {
      source = "anthropics/anthropic"
      # The provider is in beta, so a new minor version can break this module.
      version = "~> 0.1.0"
    }
  }
}
