variable "name_prefix" {
  type = string
}

variable "database_subnet_ids" {
  description = "Isolated database subnets, at least two AZs"
  type        = list(string)
}

variable "database_sg_id" {
  type = string
}

variable "kms_key_arn" {
  type = string
}

variable "engine_version" {
  type    = string
  default = "8.0.35"
}

variable "instance_class" {
  type    = string
  default = "db.t3.medium"
}

variable "replica_instance_class" {
  type    = string
  default = "db.t3.medium"
}

variable "allocated_storage" {
  type    = number
  default = 50
}

variable "max_allocated_storage" {
  description = "Ceiling for storage autoscaling"
  type        = number
  default     = 200
}

variable "database_name" {
  type    = string
  default = "ivolve"
}

variable "master_username" {
  type    = string
  default = "ivolve_admin"
}

variable "multi_az" {
  description = "Synchronous standby in a second AZ. Required in production."
  type        = bool
  default     = true
}

variable "create_read_replica" {
  type    = bool
  default = false
}

variable "backup_retention_days" {
  type    = number
  default = 14
}

variable "deletion_protection" {
  type    = bool
  default = true
}

variable "skip_final_snapshot" {
  type    = bool
  default = false
}

variable "secret_recovery_window_days" {
  type    = number
  default = 30
}

variable "tags" {
  type    = map(string)
  default = {}
}
