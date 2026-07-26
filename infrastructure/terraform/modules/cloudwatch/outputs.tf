output "sns_topic_arn" {
  description = "Topic every infrastructure alarm publishes to"
  value       = aws_sns_topic.alerts.arn
}

output "dashboard_name" {
  value = aws_cloudwatch_dashboard.platform.dashboard_name
}

output "log_group_names" {
  value = [for g in aws_cloudwatch_log_group.platform : g.name]
}
