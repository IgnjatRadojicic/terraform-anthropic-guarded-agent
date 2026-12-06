terraform {
  # Write-only arguments, which keep secrets out of state, need 1.11.
  required_version = ">= 1.11"

  required_providers {
    anthropic = {
      source = "anthropics/anthropic"
      # The provider is in beta, so a new minor version can break this module.
      version = "~> 0.1.0"
    }
  }
}
