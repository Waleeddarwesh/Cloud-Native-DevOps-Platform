###############################################################################
# Application Load Balancer — the single public entry point.
#
# TLS terminates here with an ACM certificate; plaintext is permanently
# redirected. Traffic is forwarded to the ingress-nginx NodePort on the worker
# ASG, which then routes by Host and path inside the cluster.
###############################################################################

locals {
  common_tags = merge(var.tags, { ManagedBy = "terraform", Module = "alb" })
}

resource "aws_security_group" "alb" {
  name        = "${var.name_prefix}-alb"
  description = "Public entry point for the platform"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTPS from the internet"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTP, redirected to HTTPS at the listener"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-alb" })
}

resource "aws_lb" "this" {
  name               = "${var.name_prefix}-alb"
  load_balancer_type = "application"
  internal           = false
  subnets            = var.public_subnet_ids
  security_groups    = [aws_security_group.alb.id]

  enable_deletion_protection = var.enable_deletion_protection
  enable_http2               = true
  idle_timeout               = 60
  drop_invalid_header_fields = true

  access_logs {
    bucket  = var.logs_bucket_name
    prefix  = "alb"
    enabled = true
  }

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-alb" })
}

# ingress-nginx is exposed as a NodePort; the ALB health-checks its own
# /healthz so an unhealthy ingress controller drains that node automatically.
resource "aws_lb_target_group" "ingress" {
  name     = "${var.name_prefix}-ingress"
  port     = var.ingress_node_port
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  health_check {
    enabled             = true
    path                = "/healthz"
    port                = var.ingress_health_node_port
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 15
    timeout             = 5
    matcher             = "200"
  }

  deregistration_delay = 30

  stickiness {
    type    = "lb_cookie"
    enabled = false
  }

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-ingress-tg" })
}

# Wiring the target group to the ASG means scaled-in and scaled-out nodes
# register and deregister themselves without any Terraform run.
resource "aws_autoscaling_attachment" "workers" {
  autoscaling_group_name = var.worker_asg_name
  lb_target_group_arn    = aws_lb_target_group.ingress.arn
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.acm_certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.ingress.arn
  }

  tags = local.common_tags
}

resource "aws_lb_listener" "http_redirect" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }

  tags = local.common_tags
}

# Internal NLB fronting kube-apiserver, so kubectl and worker joins survive
# the loss of any single control plane node.
resource "aws_lb" "apiserver" {
  count = var.create_apiserver_lb ? 1 : 0

  name               = "${var.name_prefix}-apiserver"
  load_balancer_type = "network"
  internal           = true
  subnets            = var.private_subnet_ids

  enable_cross_zone_load_balancing = true

  tags = merge(local.common_tags, { Name = "${var.name_prefix}-apiserver-nlb" })
}

resource "aws_lb_target_group" "apiserver" {
  count = var.create_apiserver_lb ? 1 : 0

  name        = "${var.name_prefix}-apiserver"
  port        = 6443
  protocol    = "TCP"
  target_type = "instance"
  vpc_id      = var.vpc_id

  health_check {
    protocol            = "TCP"
    port                = "6443"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    interval            = 10
  }

  tags = local.common_tags
}

resource "aws_lb_target_group_attachment" "apiserver" {
  count = var.create_apiserver_lb ? length(var.control_plane_instance_ids) : 0

  target_group_arn = aws_lb_target_group.apiserver[0].arn
  target_id        = var.control_plane_instance_ids[count.index]
  port             = 6443
}

resource "aws_lb_listener" "apiserver" {
  count = var.create_apiserver_lb ? 1 : 0

  load_balancer_arn = aws_lb.apiserver[0].arn
  port              = 6443
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.apiserver[0].arn
  }
}
