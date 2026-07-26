output "state_bucket" {
  description = "Set this as `bucket` in every environment backend.tf"
  value       = aws_s3_bucket.state.id
}

output "lock_table" {
  description = "Set this as `dynamodb_table` in every environment backend.tf"
  value       = aws_dynamodb_table.locks.name
}

output "kms_key_alias" {
  value = aws_kms_alias.state.name
}
