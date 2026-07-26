###############################################################################
# IAM — instance roles scoped to exactly what each host needs.
#
# No long-lived access keys exist anywhere in this platform. EC2 instance
# profiles supply short-lived credentials; Jenkins reads registry and secret
# material through its role, never from a file on disk.
###############################################################################

data "aws_caller_identity" "current" {}

locals {
  common_tags = merge(var.tags, { ManagedBy = "terraform", Module = "iam" })

  ec2_assume_role = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# ------------------------------------------------- kubernetes node role
resource "aws_iam_role" "node" {
  name               = "${var.name_prefix}-k8s-node"
  assume_role_policy = local.ec2_assume_role
  tags               = local.common_tags
}

# The in-tree AWS cloud provider needs to describe instances and manage the
# volumes and load balancers it creates for PersistentVolumes and Services.
resource "aws_iam_policy" "node" {
  name        = "${var.name_prefix}-k8s-node"
  description = "Cloud provider integration for kubeadm nodes"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "DescribeCluster"
        Effect = "Allow"
        Action = [
          "ec2:DescribeInstances",
          "ec2:DescribeRegions",
          "ec2:DescribeRouteTables",
          "ec2:DescribeSecurityGroups",
          "ec2:DescribeSubnets",
          "ec2:DescribeVolumes",
          "ec2:DescribeVolumesModifications",
          "ec2:DescribeAvailabilityZones",
          "ec2:DescribeTags"
        ]
        Resource = "*"
      },
      {
        Sid    = "ManageOwnedVolumes"
        Effect = "Allow"
        Action = [
          "ec2:AttachVolume",
          "ec2:DetachVolume",
          "ec2:CreateVolume",
          "ec2:DeleteVolume",
          "ec2:ModifyVolume",
          "ec2:CreateSnapshot",
          "ec2:DeleteSnapshot"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/kubernetes.io/cluster/${var.cluster_name}" = "owned"
          }
        }
      },
      {
        Sid    = "TagOnCreate"
        Effect = "Allow"
        Action = ["ec2:CreateTags"]
        Resource = [
          "arn:aws:ec2:*:*:volume/*",
          "arn:aws:ec2:*:*:snapshot/*"
        ]
        Condition = {
          StringEquals = { "ec2:CreateAction" = ["CreateVolume", "CreateSnapshot"] }
        }
      },
      {
        Sid      = "PullImages"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "PullFromPlatformRepos"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage"
        ]
        Resource = var.ecr_repository_arns
      },
      {
        Sid      = "ShipLogsAndMetrics"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents", "cloudwatch:PutMetricData"]
        Resource = "*"
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "node" {
  role       = aws_iam_role.node.name
  policy_arn = aws_iam_policy.node.arn
}

# Session Manager removes the need for inbound SSH on private nodes.
resource "aws_iam_role_policy_attachment" "node_ssm" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "node" {
  name = "${var.name_prefix}-k8s-node"
  role = aws_iam_role.node.name
  tags = local.common_tags
}

# ------------------------------------------------------------- CI/CD role
resource "aws_iam_role" "cicd" {
  name               = "${var.name_prefix}-cicd"
  assume_role_policy = local.ec2_assume_role
  tags               = local.common_tags
}

resource "aws_iam_policy" "cicd" {
  name        = "${var.name_prefix}-cicd"
  description = "Jenkins: push images, read pipeline secrets, publish artifacts"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "EcrLogin"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "PushAndPullPlatformImages"
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:PutImage",
          "ecr:DescribeImageScanFindings"
        ]
        Resource = var.ecr_repository_arns
      },
      {
        Sid    = "ReadPipelineSecrets"
        Effect = "Allow"
        Action = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
        # Scoped by path: Jenkins can read CI secrets, not application or RDS ones.
        Resource = "arn:aws:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:${var.name_prefix}/ci/*"
      },
      {
        Sid    = "PublishBuildArtifacts"
        Effect = "Allow"
        Action = ["s3:PutObject", "s3:GetObject", "s3:ListBucket", "s3:DeleteObject"]
        Resource = [
          var.artifacts_bucket_arn,
          "${var.artifacts_bucket_arn}/*"
        ]
      },
      {
        Sid      = "DecryptWithPlatformKey"
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:GenerateDataKey"]
        Resource = var.kms_key_arn
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "cicd" {
  role       = aws_iam_role.cicd.name
  policy_arn = aws_iam_policy.cicd.arn
}

resource "aws_iam_role_policy_attachment" "cicd_ssm" {
  role       = aws_iam_role.cicd.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "cicd" {
  name = "${var.name_prefix}-cicd"
  role = aws_iam_role.cicd.name
  tags = local.common_tags
}

# --------------------------------------------------- human operator role
# Engineers assume this role with MFA rather than holding standing permissions.
resource "aws_iam_role" "platform_operator" {
  count = var.create_operator_role ? 1 : 0

  name = "${var.name_prefix}-operator"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
      Action    = "sts:AssumeRole"
      Condition = {
        Bool           = { "aws:MultiFactorAuthPresent" = "true" }
        NumericLessThan = { "aws:MultiFactorAuthAge" = "3600" }
      }
    }]
  })

  max_session_duration = 3600
  tags                 = local.common_tags
}

resource "aws_iam_role_policy_attachment" "operator_readonly" {
  count      = var.create_operator_role ? 1 : 0
  role       = aws_iam_role.platform_operator[0].name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}
