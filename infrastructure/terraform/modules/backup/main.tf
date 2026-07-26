###############################################################################
# AWS Backup — one plan, tag-driven selection.
#
# Anything tagged Backup=true is protected automatically, so a new resource
# inherits the policy without anyone remembering to add it here.
###############################################################################

locals {
  common_tags = merge(var.tags, { ManagedBy = "terraform", Module = "backup" })
}

resource "aws_backup_vault" "this" {
  name        = "${var.name_prefix}-vault"
  kms_key_arn = var.kms_key_arn
  tags        = local.common_tags
}

# Vault lock enforces the retention floor even against an account admin —
# this is what makes the backups ransomware-resistant rather than merely present.
resource "aws_backup_vault_lock_configuration" "this" {
  count = var.enable_vault_lock ? 1 : 0

  backup_vault_name   = aws_backup_vault.this.name
  min_retention_days  = var.min_retention_days
  max_retention_days  = var.max_retention_days
  changeable_for_days = 3
}

resource "aws_backup_plan" "this" {
  name = "${var.name_prefix}-plan"

  rule {
    rule_name         = "daily"
    target_vault_name = aws_backup_vault.this.name
    schedule          = var.daily_schedule
    start_window      = 60
    completion_window = 300

    lifecycle {
      cold_storage_after = var.daily_cold_storage_days
      delete_after       = var.daily_retention_days
    }

    recovery_point_tags = merge(local.common_tags, { Frequency = "daily" })
  }

  rule {
    rule_name         = "weekly-long-retention"
    target_vault_name = aws_backup_vault.this.name
    schedule          = var.weekly_schedule
    start_window      = 60
    completion_window = 480

    lifecycle {
      cold_storage_after = 30
      delete_after       = var.weekly_retention_days
    }

    # Cross-region copy protects against a regional failure taking the
    # primary backups with it.
    dynamic "copy_action" {
      for_each = var.cross_region_vault_arn == null ? [] : [1]
      content {
        destination_vault_arn = var.cross_region_vault_arn
        lifecycle {
          delete_after = var.weekly_retention_days
        }
      }
    }

    recovery_point_tags = merge(local.common_tags, { Frequency = "weekly" })
  }

  tags = local.common_tags
}

resource "aws_iam_role" "backup" {
  name = "${var.name_prefix}-backup"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "backup.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

resource "aws_backup_selection" "tagged" {
  name         = "${var.name_prefix}-tagged-resources"
  plan_id      = aws_backup_plan.this.id
  iam_role_arn = aws_iam_role.backup.arn

  selection_tag {
    type  = "STRINGEQUALS"
    key   = "Backup"
    value = "true"
  }
}

resource "aws_backup_selection" "explicit" {
  count = length(var.explicit_resource_arns) > 0 ? 1 : 0

  name         = "${var.name_prefix}-explicit-resources"
  plan_id      = aws_backup_plan.this.id
  iam_role_arn = aws_iam_role.backup.arn
  resources    = var.explicit_resource_arns
}
