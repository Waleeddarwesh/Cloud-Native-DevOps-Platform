output "endpoint" {
  description = "Writer endpoint, host:port"
  value       = aws_db_instance.this.endpoint
}

output "address" {
  description = "Writer hostname"
  value       = aws_db_instance.this.address
}

output "replica_address" {
  description = "Read replica hostname, if one was created"
  value       = try(aws_db_instance.replica[0].address, null)
}

output "database_name" {
  value = aws_db_instance.this.db_name
}

output "credentials_secret_arn" {
  description = "Secrets Manager ARN holding the master credentials"
  value       = aws_secretsmanager_secret.db.arn
}
