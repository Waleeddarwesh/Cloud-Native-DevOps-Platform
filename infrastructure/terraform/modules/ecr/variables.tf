variable "name_prefix" {
  description = "Repository namespace prefix, e.g. ivolve-prod"
  type        = string
}

variable "repository_names" {
  description = "Service names to create repositories for"
  type        = list(string)
  default     = ["ivolve-api", "ivolve-storefront", "jenkins-agent"]
}

variable "kms_key_arn" {
  description = "KMS key used to encrypt image layers at rest"
  type        = string
}

variable "retained_image_count" {
  description = "How many tagged release images to keep per repository"
  type        = number
  default     = 30
}

variable "tags" {
  type    = map(string)
  default = {}
}
