###############################################################################
# Secrets Manager — the single source of truth for runtime credentials.
#
# Terraform creates the *containers* and their rotation policy. It never
# writes the values: those are populated out of band (or by RDS), so a plaintext
# secret never lands in the state file or in a tfvars file.
###############################################################################

locals {
  common_tags = merge(var.tags, { ManagedBy = "terraform", Module = "secrets-manager" })
}

resource "aws_secretsmanager_secret" "this" {
  for_each = var.secrets

  name                    = "${var.name_prefix}/${each.key}"
  description             = each.value.description
  kms_key_id              = var.kms_key_arn
  recovery_window_in_days = var.recovery_window_days

  tags = merge(local.common_tags, {
    Name  = "${var.name_prefix}-${replace(each.key, "/", "-")}"
    Owner = each.value.owner
  })
}

# Placeholder version so the secret exists and consumers fail loudly on the
# sentinel value rather than on a missing-secret error.
resource "aws_secretsmanager_secret_version" "placeholder" {
  for_each = var.secrets

  secret_id     = aws_secretsmanager_secret.this[each.key].id
  secret_string = jsonencode({ managed = "populate-out-of-band" })

  lifecycle {
    # The real value is written by an operator or a rotation lambda;
    # Terraform must never revert it on the next apply.
    ignore_changes = [secret_string]
  }
}

resource "aws_secretsmanager_secret_rotation" "this" {
  for_each = { for k, v in var.secrets : k => v if v.rotation_days != null }

  secret_id           = aws_secretsmanager_secret.this[each.key].id
  rotation_lambda_arn = var.rotation_lambda_arn

  rotation_rules {
    automatically_after_days = each.value.rotation_days
  }
}
