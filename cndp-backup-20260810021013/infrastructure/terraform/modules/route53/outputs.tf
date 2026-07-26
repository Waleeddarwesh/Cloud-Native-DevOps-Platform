output "zone_id" {
  description = "Hosted zone ID"
  value       = data.aws_route53_zone.this.zone_id
}

output "app_fqdn" {
  description = "Fully qualified application hostname"
  value       = aws_route53_record.app.fqdn
}

output "health_check_id" {
  description = "Route53 health check ID, consumed by the CloudWatch alarm"
  value       = aws_route53_health_check.app.id
}
