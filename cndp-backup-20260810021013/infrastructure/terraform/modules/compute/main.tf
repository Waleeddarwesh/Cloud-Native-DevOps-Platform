###############################################################################
# Compute — the kubeadm cluster and the CI/CD tooling host.
#
# Control plane nodes are fixed instances (etcd quorum members cannot be
# autoscaled). Workers run in an Auto Scaling Group so capacity follows demand
# and a failed node is replaced automatically.
###############################################################################

locals {
  common_tags = merge(var.tags, { ManagedBy = "terraform", Module = "compute" })

  # Rendered into user_data so a fresh node arrives with containerd, the
  # kubeadm binaries and the correct kernel settings already in place.
  node_bootstrap = templatefile("${path.module}/templates/node-bootstrap.sh.tftpl", {
    kubernetes_version = var.kubernetes_version
    containerd_version = var.containerd_version
    cluster_name       = var.cluster_name
  })
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# ------------------------------------------------------------------ bastion
resource "aws_instance" "bastion" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.bastion_instance_type
  subnet_id              = var.public_subnet_ids[0]
  key_name               = var.key_pair_name
  vpc_security_group_ids = [var.bastion_sg_id]

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only — blocks SSRF credential theft
    http_endpoint               = "enabled"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-bastion"
    Role = "bastion"
  })
}

# ----------------------------------------------------------- control plane
resource "aws_instance" "control_plane" {
  count = var.control_plane_count

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.control_plane_instance_type
  subnet_id              = var.private_subnet_ids[count.index % length(var.private_subnet_ids)]
  key_name               = var.key_pair_name
  vpc_security_group_ids = [var.control_plane_sg_id]
  iam_instance_profile   = var.node_instance_profile_name
  user_data              = local.node_bootstrap

  metadata_options {
    http_tokens                 = "required"
    http_endpoint               = "enabled"
    http_put_response_hop_limit = 2 # pods on the host need one extra hop
  }

  root_block_device {
    volume_size           = var.control_plane_disk_gb
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = false # etcd data survives an accidental terminate
  }

  tags = merge(local.common_tags, {
    Name                                        = "${var.name_prefix}-cp-${count.index + 1}"
    Role                                        = "control-plane"
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
  })

  lifecycle {
    ignore_changes = [ami] # never silently replace an etcd member
  }
}

# ------------------------------------------------------------- worker ASG
resource "aws_launch_template" "worker" {
  name_prefix   = "${var.name_prefix}-worker-"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.worker_instance_type
  key_name      = var.key_pair_name
  user_data     = base64encode(local.node_bootstrap)

  iam_instance_profile {
    name = var.node_instance_profile_name
  }

  vpc_security_group_ids = [var.worker_sg_id]

  metadata_options {
    http_tokens                 = "required"
    http_endpoint               = "enabled"
    http_put_response_hop_limit = 2
  }

  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size           = var.worker_disk_gb
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags = merge(local.common_tags, {
      Name                                        = "${var.name_prefix}-worker"
      Role                                        = "worker"
      "kubernetes.io/cluster/${var.cluster_name}" = "owned"
    })
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_autoscaling_group" "worker" {
  name                = "${var.name_prefix}-workers"
  vpc_zone_identifier = var.private_subnet_ids
  min_size            = var.worker_min_size
  max_size            = var.worker_max_size
  desired_capacity    = var.worker_desired_capacity

  health_check_type         = "EC2"
  health_check_grace_period = 300

  launch_template {
    id      = aws_launch_template.worker.id
    version = "$Latest"
  }

  # Replace nodes a few at a time so the cluster never loses quorum of capacity.
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 66
      instance_warmup        = 300
    }
  }

  dynamic "tag" {
    for_each = merge(local.common_tags, {
      Name                                        = "${var.name_prefix}-worker"
      Role                                        = "worker"
      "kubernetes.io/cluster/${var.cluster_name}" = "owned"
    })
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Scale on aggregate CPU: simple, and it matches how the cluster autoscaler
# would behave without adding a second control loop to reason about.
resource "aws_autoscaling_policy" "worker_cpu" {
  name                   = "${var.name_prefix}-worker-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.worker.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.worker_cpu_target
  }
}

# ---------------------------------------------------------- CI/CD tooling host
resource "aws_instance" "cicd" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.cicd_instance_type
  subnet_id              = var.private_subnet_ids[0]
  key_name               = var.key_pair_name
  vpc_security_group_ids = [var.cicd_sg_id]
  iam_instance_profile   = var.cicd_instance_profile_name

  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  root_block_device {
    volume_size           = var.cicd_disk_gb
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = false # Jenkins job history and Nexus blobs
  }

  tags = merge(local.common_tags, {
    Name = "${var.name_prefix}-cicd"
    Role = "cicd"
  })
}
