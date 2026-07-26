output "security_group_id" {
  description = "ALB security group, referenced by node ingress rules"
  value       = aws_security_group.alb.id
}

output "dns_name" {
  value = aws_lb.this.dns_name
}

output "zone_id" {
  value = aws_lb.this.zone_id
}

output "target_group_arn" {
  value = aws_lb_target_group.ingress.arn
}

output "apiserver_endpoint" {
  description = "Internal endpoint kubeadm uses as controlPlaneEndpoint"
  value       = try("${aws_lb.apiserver[0].dns_name}:6443", null)
}
