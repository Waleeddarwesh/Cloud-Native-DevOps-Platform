output "node_instance_profile_name" {
  description = "Instance profile attached to Kubernetes nodes"
  value       = aws_iam_instance_profile.node.name
}

output "node_role_arn" {
  value = aws_iam_role.node.arn
}

output "cicd_instance_profile_name" {
  description = "Instance profile attached to the CI/CD host"
  value       = aws_iam_instance_profile.cicd.name
}

output "cicd_role_arn" {
  value = aws_iam_role.cicd.arn
}

output "operator_role_arn" {
  description = "MFA-gated role engineers assume for read access"
  value       = try(aws_iam_role.platform_operator[0].arn, null)
}
