variable "name_prefix" { type = string }
variable "kms_key_arn" { type = string }

variable "secrets" {
  description = "Secret containers to create, keyed by path below the name prefix"
  type = map(object({
    description   = string
    owner         = string
    rotation_days = optional(number)
  }))

  default = {
    "ci/dockerhub"     = { description = "Container registry credentials for Jenkins", owner = "platform" }
    "ci/github"        = { description = "GitHub token used to push GitOps commits", owner = "platform", rotation_days = 90 }
    "ci/sonarqube"     = { description = "SonarQube analysis token", owner = "platform", rotation_days = 90 }
    "ci/argocd"        = { description = "ArgoCD admin credentials", owner = "platform" }
    "app/session-key"  = { description = "Application session signing key", owner = "application", rotation_days = 30 }
  }
}

variable "rotation_lambda_arn" {
  description = "Lambda performing rotation for secrets that declare rotation_days"
  type        = string
  default     = null
}

variable "recovery_window_days" {
  type    = number
  default = 30
}

variable "tags" {
  type    = map(string)
  default = {}
}
