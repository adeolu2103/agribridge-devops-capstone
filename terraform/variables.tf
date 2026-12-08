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