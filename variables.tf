# --- The agent ---

variable "name" {
  description = "Name for the agent and everything created with it, such as \"terraform-reviewer\"."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,48}[a-z0-9]$", var.name))
    error_message = "Use 3 to 50 lowercase letters, digits and hyphens. Start with a letter and don't end with a hyphen."
  }
}

variable "model" {
  description = "Claude model ID, such as \"claude-opus-5-5\". Your policy decides which models are approved."
  type        = string
  nullable    = false

  validation {
    condition     = startswith(var.model, "claude-")
    error_message = "Use a Claude model ID, such as \"claude-opus-5-5\"."
  }
}

variable "effort" {
  description = "How hard the model works: low, medium, high, xhigh or max. Not every model supports every level. When left out, the model's default applies, but Terraform won't undo a change made by hand."
  type        = string
  default     = null

  validation {
    condition     = var.effort == null || contains(["low", "medium", "high", "xhigh", "max"], coalesce(var.effort, "none"))
    error_message = "Use low, medium, high, xhigh or max."
  }
}

variable "system_prompt" {
  description = "The agent's standing instructions. Stored in state as plain text, so never put a secret here."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.system_prompt) != ""
    error_message = "The system prompt can't be empty."
  }
}

variable "task" {
  description = "The message that starts each run. Stored in state as plain text, so never put a secret here."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.task) != ""
    error_message = "The task can't be empty."
  }
}

# --- What it can reach ---

variable "allowed_hosts" {
  description = "The only hosts the sandbox can reach, such as [\"api.github.com\"]. Empty means none."
  type        = set(string)
  default     = []
  nullable    = false

  validation {
    condition = alltrue([
      for host in var.allowed_hosts :
      can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]$", host))
    ])
    error_message = "Use full lowercase hostnames, such as \"api.github.com\". Wildcards, IP addresses, URLs, ports and paths aren't allowed."
  }
}

variable "github_repository" {
  description = <<-EOT
    GitHub repository to copy into the sandbox for each run.
    For a private one, also set repository_token. Raise token_version whenever that token changes.
  EOT
  type = object({
    url           = string
    branch        = optional(string)
    token_version = optional(number, 1)
  })
  default = null

  validation {
    condition = var.github_repository == null || can(
      regex("^https://github\\.com/[A-Za-z0-9-]+/[A-Za-z0-9._-]+$", var.github_repository.url)
    )
    error_message = "Use a URL like \"https://github.com/owner/name\", with no token in it."
  }
}

variable "repository_token" {
  description = "Token for a private github_repository. The agent can use it through git for the whole run, so with write access it could push. Give it read-only access to that one repository."
  type        = string
  default     = null
  sensitive   = true
  ephemeral   = true

  validation {
    condition     = var.repository_token == null || var.github_repository != null
    error_message = "repository_token needs github_repository to be set."
  }
}

# --- Secrets it can use ---

variable "secrets" {
  description = <<-EOT
    Secrets the agent can use, keyed by environment variable name. The sandbox only holds a placeholder.
    The real value is added to request headers sent to that secret's allowed_hosts.
    Raise version whenever the value changes, because Terraform can't see that by itself.
  EOT
  type = map(object({
    allowed_hosts = set(string)
    version       = optional(number, 1)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for name in keys(var.secrets) : can(regex("^[A-Z][A-Z0-9_]*$", name))])
    error_message = "Name secrets like environment variables, such as GITHUB_TOKEN."
  }

  # The placeholder would replace a variable that the sandbox itself needs.
  validation {
    condition = alltrue([
      for name in keys(var.secrets) :
      !can(regex("^(PATH|HOME|USER|SHELL|PWD|TMPDIR|IFS|ENV|BASH_ENV|SSL_CERT_FILE|SSL_CERT_DIR)$|^LD_|_PROXY$", name))
    ])
    error_message = "That name is used by the system, such as PATH, LD_PRELOAD or HTTPS_PROXY. Pick another one."
  }

  validation {
    condition = alltrue([
      for secret in values(var.secrets) :
      length(secret.allowed_hosts) >= 1 && length(secret.allowed_hosts) <= 16
    ])
    error_message = "Each secret needs 1 to 16 allowed_hosts."
  }

  validation {
    condition = alltrue([
      for secret in values(var.secrets) :
      length(setsubtract(secret.allowed_hosts, var.allowed_hosts)) == 0
    ])
    error_message = "A secret can only be used on hosts that are also in the module's allowed_hosts."
  }
}

variable "secret_values" {
  description = "The value of each secret, under the same names as in secrets. Never stored in state or plans."
  type        = map(string)
  default     = {}
  nullable    = false
  sensitive   = true
  ephemeral   = true

  validation {
    condition     = toset(keys(var.secret_values)) == toset(keys(var.secrets))
    error_message = "secret_values and secrets must have exactly the same names."
  }

  validation {
    condition     = alltrue([for value in values(var.secret_values) : try(trimspace(value) != "", false)])
    error_message = "A secret value can't be empty."
  }
}

# --- When it runs and what it can spend ---

variable "max_run_cost_usd" {
  description = "The most one run can spend, in US dollars at list price, such as 0.5. A run stops after the step that reaches it, so it can go over by about one step. There is no default, so the limit is always a decision."
  type        = number
  nullable    = false

  validation {
    condition     = var.max_run_cost_usd >= 0.01 && tonumber(format("%.2f", var.max_run_cost_usd)) == var.max_run_cost_usd
    error_message = "Use at least 0.01, with no more than two decimals."
  }
}

variable "schedule" {
  description = "When the agent runs by itself. Leave it out to start runs by hand."
  type = object({
    cron     = string
    timezone = optional(string, "UTC")
  })
  default = null

  validation {
    condition     = var.schedule == null || can(regex("^\\S+( \\S+){4}$", var.schedule.cron))
    error_message = "Use a cron expression with five fields, such as \"0 9 * * 1\" for Mondays at 09:00."
  }
}

# --- Safety ---

variable "deletion_protection" {
  description = "Stops Terraform from destroying or replacing the agent, environment and vault. To remove them, set this to false and apply that first."
  type        = bool
  default     = true
  nullable    = false
}
