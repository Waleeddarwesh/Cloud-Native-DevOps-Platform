variable "name_prefix" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "private_subnet_ids" {
  type = list(string)
}

variable "worker_asg_name" {
  description = "Worker Auto Scaling Group registered against the ingress target group"
  type        = string
}

variable "control_plane_instance_ids" {
  description = "Control plane instances behind the internal apiserver NLB"
  type        = list(string)
  default     = []
}

variable "acm_certificate_arn" {
  description = "ACM certificate for the platform hostname"
  type        = string
}

variable "logs_bucket_name" {
  description = "S3 bucket receiving ALB access logs"
  type        = string
}

variable "ingress_node_port" {
  description = "NodePort exposed by ingress-nginx for HTTP traffic"
  type        = number
  default     = 30080
}

variable "ingress_health_node_port" {
  description = "NodePort exposed by ingress-nginx for its own health endpoint"
  type        = number
  default     = 30254
}

variable "create_apiserver_lb" {
  description = "Create the internal NLB in front of kube-apiserver (HA control plane)"
  type        = bool
  default     = false
}

variable "enable_deletion_protection" {
  type    = bool
  default = true
}

variable "tags" {
  type    = map(string)
  default = {}
}
