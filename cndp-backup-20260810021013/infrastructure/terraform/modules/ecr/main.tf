###############################################################################
# ECR — one repository per service, immutable tags, scan on push.
###############################################################################

resource "aws_ecr_repository" "this" {
  for_each = toset(var.repository_names)

  name = "${var.name_prefix}/${each.value}"

  # Immutable tags are what make the GitOps commit trustworthy: the digest
  # behind ivolve-api:42 can never change after the pipeline recorded it.
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = var.kms_key_arn
  }

  tags = merge(var.tags, { Name = "${var.name_prefix}-${each.value}", ManagedBy = "terraform" })
}

# Keep the last N release images and expire untagged layers quickly, so storage
# does not grow without bound as the pipeline pushes on every merge.
resource "aws_ecr_lifecycle_policy" "this" {
  for_each   = aws_ecr_repository.this
  repository = each.value.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Expire untagged images after 7 days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Retain only the ${var.retained_image_count} most recent release images"
        selection = {
          tagStatus     = "tagged"
          tagPrefixList = ["v", "release"]
          countType     = "imageCountMoreThan"
          countNumber   = var.retained_image_count
        }
        action = { type = "expire" }
      }
    ]
  })
}
