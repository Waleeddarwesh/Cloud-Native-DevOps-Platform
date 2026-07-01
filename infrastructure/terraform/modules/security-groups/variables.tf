variable "name_prefix" {
  description = "Prefix applied to every security group name"
  type        = string
}

variable "vpc_id" {
  description = "VPC the security groups belong to"
  type        = string
}

variable "cluster_name" {
  description = "Kubernetes cluster name, used for the kubernetes.io/cluster tag"
  type        = string
  default     = "ivolve"
}

variable "alb_security_group_id" {
  description = "Security group of the load balancer allowed to reach node ports"
  type        = string
}

variable "trusted_admin_cidrs" {
  description = "Operator networks permitted to SSH into the bastion. Never 0.0.0.0/0."
  type        = list(string)

  validation {
    condition     = !contains(var.trusted_admin_cidrs, "0.0.0.0/0")
    error_message = "Opening SSH to 0.0.0.0/0 is not permitted; supply specific operator CIDRs."
  }
}

variable "tags" {
  description = "Tags merged into every resource"
  type        = map(string)
  default     = {}
}
