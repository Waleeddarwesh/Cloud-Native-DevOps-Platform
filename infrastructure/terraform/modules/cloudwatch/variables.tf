variable "name_prefix" { type = string }
variable "aws_region" { type = string }
variable "kms_key_arn" { type = string }

variable "alert_email_addresses" {
  description = "Addresses subscribed to the platform SNS topic"
  type        = list(string)
  default     = []
}

variable "log_group_names" {
  type    = list(string)
  default = ["jenkins", "kubernetes", "application"]
}

variable "log_retention_days" {
  type    = number
  default = 90
}

variable "worker_asg_name" { type = string }

variable "worker_min_healthy" {
  description = "Alarm if in-service workers fall below this count"
  type        = number
  default     = 2
}

variable "control_plane_instance_ids" {
  type    = list(string)
  default = []
}

variable "rds_instance_id" { type = string }

variable "rds_max_connections_threshold" {
  type    = number
  default = 400
}

variable "alb_arn_suffix" { type = string }
variable "alb_target_group_suffix" { type = string }

variable "alb_5xx_threshold" {
  type    = number
  default = 25
}

variable "latency_p99_threshold_seconds" {
  type    = number
  default = 2
}

variable "tags" {
  type    = map(string)
  default = {}
}
