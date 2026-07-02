variable "name_prefix" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "cluster_name" {
  description = "Cluster name used in the volume ownership condition"
  type        = string
  default     = "ivolve"
}

variable "ecr_repository_arns" {
  description = "ARNs of the ECR repositories the platform may pull from and push to"
  type        = list(string)
}

variable "artifacts_bucket_arn" {
  description = "S3 bucket receiving build artifacts and reports"
  type        = string
}

variable "kms_key_arn" {
  description = "Platform KMS key"
  type        = string
}

variable "create_operator_role" {
  description = "Create the MFA-gated human operator role"
  type        = bool
  default     = true
}

variable "tags" {
  type    = map(string)
  default = {}
}
