###############################################################################
# Route53 — public zone plus the records that front the platform.
###############################################################################

data "aws_route53_zone" "this" {
  name         = var.domain_name
  private_zone = false
}

# Application entry point, aliased to the ALB so it follows the LB's IPs.
resource "aws_route53_record" "app" {
  zone_id = data.aws_route53_zone.this.zone_id
  name    = var.app_subdomain
  type    = "A"

  alias {
    name                   = var.alb_dns_name
    zone_id                = var.alb_zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_record" "wildcard" {
  zone_id = data.aws_route53_zone.this.zone_id
  name    = "*.${var.app_subdomain}"
  type    = "A"

  alias {
    name                   = var.alb_dns_name
    zone_id                = var.alb_zone_id
    evaluate_target_health = true
  }
}

# Health check drives the CloudWatch alarm that pages on total outage.
resource "aws_route53_health_check" "app" {
  fqdn              = var.app_subdomain
  port              = 443
  type              = "HTTPS"
  resource_path     = "/healthz"
  failure_threshold = 3
  request_interval  = 30

  tags = merge(var.tags, { Name = "${var.name_prefix}-app-health" })
}
