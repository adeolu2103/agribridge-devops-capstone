variable "assessment_end_utc" {
  description = "UTC date and time when the seven-day assessor access period ends."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = var.assessment_end_utc == null || (
      can(regex(
        "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$",
        var.assessment_end_utc
      )) &&
      can(formatdate("YYYY-MM-DD'T'hh:mm:ss'Z'", var.assessment_end_utc))
    )

    error_message = "assessment_end_utc must be a valid UTC date and time in YYYY-MM-DDTHH:MM:SSZ format."
  }
}

variable "pgpassword" {
  description = "PostgreSQL password supplied securely at runtime."
  type        = string
  sensitive   = true
  ephemeral   = true
  nullable    = false

  validation {
    condition     = length(trimspace(var.pgpassword)) > 0
    error_message = "pgpassword must not be empty."
  }
}

variable "jwt_secret" {
  description = "JWT signing secret supplied securely at runtime."
  type        = string
  sensitive   = true
  ephemeral   = true
  nullable    = false

  validation {
    condition     = length(trimspace(var.jwt_secret)) > 0
    error_message = "jwt_secret must not be empty."
  }
}

variable "seed_password" {
  description = "Demo seed password supplied securely at runtime."
  type        = string
  sensitive   = true
  ephemeral   = true
  nullable    = false

  validation {
    condition     = length(trimspace(var.seed_password)) > 0
    error_message = "seed_password must not be empty."
  }
}

variable "app_secret_version" {
  description = "Increment this number when intentionally rotating application secrets."
  type        = number
  default     = 1

  validation {
    condition     = var.app_secret_version >= 1 && floor(var.app_secret_version) == var.app_secret_version
    error_message = "app_secret_version must be a positive whole number."
  }
}
