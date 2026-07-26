variable "project_name" {
  description = "Platform name, used as the resource name prefix"
  type        = string
  default     = "ivolve"
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "owner" {
  description = "Team accountable for these resources"
  type        = string
  default     = "platform-engineering"
}

variable "cost_center" {
  type    = string
  default = "engineering"
}

variable "repository_url" {
  description = "Repository this infrastructure is defined in"
  type        = string
  default     = "https://github.com/WaleedDarwesh/cloud-native-devops-platform"
}

variable "cluster_name" {
  type    = string
  default = "ivolve"
}

variable "kubernetes_version" {
  type    = string
  default = "1.30.4"
}

variable "vpc_cidr" {
  type    = string
  default = "10.15.0.0/16"
}

variable "availability_zones" {
  type    = list(string)
  default = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

variable "key_pair_name" {
  description = "Existing EC2 key pair for break-glass SSH"
  type        = string
}

variable "trusted_admin_cidrs" {
  description = "Operator networks permitted to reach the bastion"
  type        = list(string)
}

variable "domain_name" {
  description = "Apex domain of the existing public hosted zone"
  type        = string
}

variable "app_subdomain" {
  description = "Hostname the platform is served on"
  type        = string
}

variable "acm_certificate_arn" {
  description = "ACM certificate covering app_subdomain and its wildcard"
  type        = string
}

variable "ecr_repositories" {
  type    = list(string)
  default = ["ivolve-api", "ivolve-storefront", "jenkins-agent"]
}

variable "alert_email_addresses" {
  type    = list(string)
  default = []
}
