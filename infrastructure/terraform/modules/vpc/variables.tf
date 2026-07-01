variable "name_prefix" {
  description = "Prefix applied to every resource name, e.g. ivolve-prod"
  type        = string
}

variable "aws_region" {
  description = "AWS region hosting the VPC"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC. Must be a /16 to leave room for /20 subnets."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && tonumber(split("/", var.vpc_cidr)[1]) <= 16
    error_message = "vpc_cidr must be a valid CIDR of /16 or larger."
  }
}

variable "availability_zones" {
  description = "AZs to spread subnets across. Two or more for high availability."
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) >= 2
    error_message = "At least two availability zones are required for high availability."
  }
}

variable "single_nat_gateway" {
  description = "Use one shared NAT gateway instead of one per AZ. Cheaper, but not HA."
  type        = bool
  default     = false
}

variable "enable_flow_logs" {
  description = "Ship VPC flow logs to S3 for network forensics"
  type        = bool
  default     = true
}

variable "flow_logs_bucket_arn" {
  description = "ARN of the S3 bucket receiving flow logs"
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags merged into every resource"
  type        = map(string)
  default     = {}
}
