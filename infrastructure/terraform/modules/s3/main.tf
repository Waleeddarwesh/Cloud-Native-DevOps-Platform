###############################################################################
# S3 — platform buckets. Every bucket is private, encrypted, versioned, and
# has public access blocked at the account-boundary level.
#
#   artifacts : build outputs, SBOMs, Trivy and Sonar reports
#   logs      : ALB access logs and VPC flow logs
#   backup    : Velero cluster backups and etcd snapshots
###############################################################################

locals {
  common_tags = merge(var.tags, { ManagedBy = "terraform", Module = "s3" })

  buckets = {
    artifacts = { name = "${var.name_prefix}-artifacts", expire_days = var.artifact_retention_days }
    logs      = { name = "${var.name_prefix}-logs", expire_days = var.log_retention_days }
    backup    = { name = "${var.name_prefix}-backup", expire_days = var.backup_retention_days }
  }
}

resource "aws_kms_key" "platform" {
  description             = "Platform-wide key for S3, ECR, RDS and Secrets Manager"
  deletion_window_in_days = 30
  enable_key_rotation     = true # annual automatic rotation
  tags                    = merge(local.common_tags, { Name = "${var.name_prefix}-kms" })
}

resource "aws_kms_alias" "platform" {
  name          = "alias/${var.name_prefix}"
  target_key_id = aws_kms_key.platform.key_id
}

resource "aws_s3_bucket" "this" {
  for_each = local.buckets

  bucket = each.value.name
  tags   = merge(local.common_tags, { Name = each.value.name, Purpose = each.key })
}

resource "aws_s3_bucket_public_access_block" "this" {
  for_each = aws_s3_bucket.this

  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.platform.arn
    }
    # Cuts KMS request cost dramatically on buckets with many small objects.
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_versioning" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  rule {
    id     = "transition-and-expire"
    status = "Enabled"

    filter {}

    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }

    transition {
      days          = 90
      storage_class = "GLACIER_IR"
    }

    expiration {
      days = local.buckets[each.key].expire_days
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# Deny any request that is not TLS-protected — belt and braces alongside
# the bucket policy defaults.
resource "aws_s3_bucket_policy" "tls_only" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource = [
        each.value.arn,
        "${each.value.arn}/*"
      ]
      Condition = {
        Bool = { "aws:SecureTransport" = "false" }
      }
    }]
  })
}
