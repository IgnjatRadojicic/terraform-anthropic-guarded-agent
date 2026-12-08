variable "name" {
  description = "Name of the team. Used for the workspace, the service account and the login rule."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,38}[a-z0-9]$", var.name))
    error_message = "Use 3 to 40 lowercase letters, digits and hyphens. Start with a letter and don't end with a hyphen."
  }
}

variable "members" {
  description = "People in the workspace, as a map of user ID to role. Every role except workspace_user can create API keys and run agents outside Terraform, so keep this list short. Leave out organization admins, who already have access."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition = alltrue([
      for role in values(var.members) : contains(["workspace_user", "workspace_restricted_developer", "workspace_developer", "workspace_admin"], role)
    ])
    error_message = "Each role must be workspace_user, workspace_restricted_developer, workspace_developer or workspace_admin."
  }
}

variable "deletion_protection" {
  description = "Stops Terraform from destroying or replacing the workspace, the service account and the login rule, which would archive them for good. To remove them, set this to false and apply that first."
  type        = bool
  default     = true
  nullable    = false
}
