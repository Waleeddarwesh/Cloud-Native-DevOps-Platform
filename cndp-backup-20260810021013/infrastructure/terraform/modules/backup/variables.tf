variable "name_prefix" { type = string }
variable "kms_key_arn" { type = string }

variable "daily_schedule" {
  description = "Cron for the daily backup rule (UTC)"
  type        = string
  default     = "cron(0 3 * * ? *)"
}

variable "weekly_schedule" {
  type    = string
  default = "cron(0 4 ? * SUN *)"
}

variable "daily_retention_days" {
  type    = number
  default = 35
}

variable "daily_cold_storage_days" {
  type    = number
  default = 8
}

variable "weekly_retention_days" {
  type    = number
  default = 365
}

variable "min_retention_days" {
  type    = number
  default = 7
}

variable "max_retention_days" {
  type    = number
  default = 400
}

variable "enable_vault_lock" {
  description = "Enforce the retention floor with Vault Lock (compliance mode)"
  type        = bool
  default     = false
}

variable "cross_region_vault_arn" {
  description = "Vault in a second region to copy weekly recovery points into"
  type        = string
  default     = null
}

variable "explicit_resource_arns" {
  description = "Resources to protect regardless of tags (e.g. the RDS instance)"
  type        = list(string)
  default     = []
}

variable "tags" {
  type    = map(string)
  default = {}
}
