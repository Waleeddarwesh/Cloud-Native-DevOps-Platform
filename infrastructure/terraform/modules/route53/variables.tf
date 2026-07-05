variable "name_prefix" {
  type = string
}

variable "domain_name" {
  description = "Apex domain of an existing public hosted zone"
  type        = string
}

variable "app_subdomain" {
  description = "Fully qualified name the platform is served on"
  type        = string
}

variable "alb_dns_name" {
  type = string
}

variable "alb_zone_id" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}
