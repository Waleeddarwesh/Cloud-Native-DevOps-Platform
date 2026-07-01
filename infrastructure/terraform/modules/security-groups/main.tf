###############################################################################
# Security groups — least privilege. Sources are expressed as security-group
# references rather than CIDRs wherever the peer is another workload in the VPC,
# so the rules stay correct when instances are replaced.
###############################################################################

locals {
  common_tags = merge(var.tags, { ManagedBy = "terraform", Module = "security-groups" })
}

# ------------------------------------------------------------------ bastion
resource "aws_security_group" "bastion" {
  name        = "${var.name_prefix}-bastion"
  description = "SSH entry point; the only host reachable from operator networks"
  vpc_id      = var.vpc_id

  ingress {
    description = "SSH from trusted operator networks only"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = var.trusted_admin_cidrs
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-bastion" })
}

# ----------------------------------------------- kubernetes node groups
resource "aws_security_group" "control_plane" {
  name        = "${var.name_prefix}-k8s-control-plane"
  description = "kubeadm control plane nodes"
  vpc_id      = var.vpc_id

  tags = merge(local.common_tags, {
    Name                                        = "${var.name_prefix}-k8s-control-plane"
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
  })
}

resource "aws_security_group" "worker" {
  name        = "${var.name_prefix}-k8s-worker"
  description = "kubeadm worker nodes"
  vpc_id      = var.vpc_id

  tags = merge(local.common_tags, {
    Name                                        = "${var.name_prefix}-k8s-worker"
    "kubernetes.io/cluster/${var.cluster_name}" = "owned"
  })
}

# Rules live in standalone resources: inline blocks referencing each other would
# create a circular dependency between the two node security groups.

resource "aws_security_group_rule" "cp_ssh_from_bastion" {
  type                     = "ingress"
  from_port                = 22
  to_port                  = 22
  protocol                 = "tcp"
  security_group_id        = aws_security_group.control_plane.id
  source_security_group_id = aws_security_group.bastion.id
  description              = "SSH via bastion only"
}

resource "aws_security_group_rule" "cp_apiserver_from_lb" {
  type                     = "ingress"
  from_port                = 6443
  to_port                  = 6443
  protocol                 = "tcp"
  security_group_id        = aws_security_group.control_plane.id
  source_security_group_id = var.alb_security_group_id
  description              = "kube-apiserver via the internal load balancer"
}

resource "aws_security_group_rule" "cp_apiserver_from_workers" {
  type                     = "ingress"
  from_port                = 6443
  to_port                  = 6443
  protocol                 = "tcp"
  security_group_id        = aws_security_group.control_plane.id
  source_security_group_id = aws_security_group.worker.id
  description              = "kubelet -> kube-apiserver"
}

resource "aws_security_group_rule" "cp_etcd" {
  type              = "ingress"
  from_port         = 2379
  to_port           = 2380
  protocol          = "tcp"
  security_group_id = aws_security_group.control_plane.id
  self              = true
  description       = "etcd client and peer traffic between control plane members"
}

resource "aws_security_group_rule" "cp_components" {
  type              = "ingress"
  from_port         = 10250
  to_port           = 10259
  protocol          = "tcp"
  security_group_id = aws_security_group.control_plane.id
  self              = true
  description       = "kubelet, kube-scheduler, kube-controller-manager"
}

resource "aws_security_group_rule" "cp_kubelet_from_workers" {
  type                     = "ingress"
  from_port                = 10250
  to_port                  = 10250
  protocol                 = "tcp"
  security_group_id        = aws_security_group.control_plane.id
  source_security_group_id = aws_security_group.worker.id
  description              = "metrics-server scraping"
}

resource "aws_security_group_rule" "cp_calico_bgp" {
  type                     = "ingress"
  from_port                = 179
  to_port                  = 179
  protocol                 = "tcp"
  security_group_id        = aws_security_group.control_plane.id
  source_security_group_id = aws_security_group.worker.id
  description              = "Calico BGP peering"
}

resource "aws_security_group_rule" "cp_calico_vxlan" {
  type                     = "ingress"
  from_port                = 4789
  to_port                  = 4789
  protocol                 = "udp"
  security_group_id        = aws_security_group.control_plane.id
  source_security_group_id = aws_security_group.worker.id
  description              = "Calico VXLAN overlay"
}

resource "aws_security_group_rule" "cp_egress" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  security_group_id = aws_security_group.control_plane.id
  cidr_blocks       = ["0.0.0.0/0"]
}

resource "aws_security_group_rule" "worker_ssh_from_bastion" {
  type                     = "ingress"
  from_port                = 22
  to_port                  = 22
  protocol                 = "tcp"
  security_group_id        = aws_security_group.worker.id
  source_security_group_id = aws_security_group.bastion.id
  description              = "SSH via bastion only"
}

resource "aws_security_group_rule" "worker_kubelet_from_cp" {
  type                     = "ingress"
  from_port                = 10250
  to_port                  = 10250
  protocol                 = "tcp"
  security_group_id        = aws_security_group.worker.id
  source_security_group_id = aws_security_group.control_plane.id
  description              = "kube-apiserver -> kubelet (logs, exec, metrics)"
}

resource "aws_security_group_rule" "worker_nodeport_from_alb" {
  type                     = "ingress"
  from_port                = 30000
  to_port                  = 32767
  protocol                 = "tcp"
  security_group_id        = aws_security_group.worker.id
  source_security_group_id = var.alb_security_group_id
  description              = "ALB -> ingress-nginx NodePort"
}

resource "aws_security_group_rule" "worker_mesh" {
  type              = "ingress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  security_group_id = aws_security_group.worker.id
  self              = true
  description       = "Pod-to-pod traffic between workers"
}

resource "aws_security_group_rule" "worker_calico_from_cp" {
  type                     = "ingress"
  from_port                = 4789
  to_port                  = 4789
  protocol                 = "udp"
  security_group_id        = aws_security_group.worker.id
  source_security_group_id = aws_security_group.control_plane.id
  description              = "Calico VXLAN from control plane"
}

resource "aws_security_group_rule" "worker_egress" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  security_group_id = aws_security_group.worker.id
  cidr_blocks       = ["0.0.0.0/0"]
}

# -------------------------------------------------------------- CI/CD tooling
resource "aws_security_group" "cicd" {
  name        = "${var.name_prefix}-cicd"
  description = "Jenkins controller, SonarQube and Nexus"
  vpc_id      = var.vpc_id

  ingress {
    description     = "Jenkins and Nexus UIs, published through the ALB"
    from_port       = 8080
    to_port         = 8081
    protocol        = "tcp"
    security_groups = [var.alb_security_group_id]
  }

  ingress {
    description     = "SonarQube UI"
    from_port       = 9000
    to_port         = 9000
    protocol        = "tcp"
    security_groups = [var.alb_security_group_id]
  }

  ingress {
    description     = "SSH via bastion"
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    security_groups = [aws_security_group.bastion.id]
  }

  ingress {
    description = "JNLP inbound agents"
    from_port   = 50000
    to_port     = 50000
    protocol    = "tcp"
    self        = true
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-cicd" })
}

# -------------------------------------------------------------------- RDS
resource "aws_security_group" "database" {
  name        = "${var.name_prefix}-rds"
  description = "MySQL — reachable only from workloads inside the VPC"
  vpc_id      = var.vpc_id

  ingress {
    description     = "MySQL from Kubernetes workers"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.worker.id]
  }

  ingress {
    description     = "MySQL from CI/CD tooling (schema migrations)"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.cicd.id]
  }

  # Deliberately no egress rule: RDS never initiates outbound connections.

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-rds" })
}
