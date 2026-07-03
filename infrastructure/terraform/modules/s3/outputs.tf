output "kms_key_arn" {
  description = "Platform KMS key, reused by ECR, RDS, Secrets Manager and Backup"
  value       = aws_kms_key.platform.arn
}

output "kms_key_id" {
  value = aws_kms_key.platform.key_id
}

output "artifacts_bucket_arn" {
  value = aws_s3_bucket.this["artifacts"].arn
}

output "artifacts_bucket_name" {
  value = aws_s3_bucket.this["artifacts"].bucket
}

output "logs_bucket_arn" {
  value = aws_s3_bucket.this["logs"].arn
}

output "logs_bucket_name" {
  value = aws_s3_bucket.this["logs"].bucket
}

output "backup_bucket_arn" {
  value = aws_s3_bucket.this["backup"].arn
}

output "backup_bucket_name" {
  value = aws_s3_bucket.this["backup"].bucket
}
