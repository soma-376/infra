variable "emulator_certificate_ids" {
  description = "AWS Emulator에서 발급한 기본·추가 ACM 인증서 ID. 기본값은 추적된 dev 인증서 ID를 사용한다."
  type        = object({ default = string, additional = list(string) })
  default     = null

  validation {
    condition = var.emulator_certificate_ids == null ? true : (
      alltrue([
        for id in concat([var.emulator_certificate_ids.default], var.emulator_certificate_ids.additional) :
        can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", id))
      ]) &&
      length(distinct(concat([var.emulator_certificate_ids.default], var.emulator_certificate_ids.additional))) ==
      length(var.emulator_certificate_ids.additional) + 1 &&
      length(var.emulator_certificate_ids.additional) == 1
    )
    error_message = "에뮬레이터 기본 인증서 한 개와 추가 인증서 한 개의 서로 다른 UUID가 필요합니다."
  }
}

locals {
  dev_certificates = var.emulator_certificate_ids == null ? {
    default    = local.dev_profile.certificates.defaultId
    additional = [for item in local.dev_profile.certificates.additional : item.id]
  } : var.emulator_certificate_ids
  dev_alb_rules = jsondecode(file("${path.module}/alb-routes.json"))
  dev_target_groups = {
    ingest     = { suffix = "ingest", port = 30416 }
    enrollment = { suffix = "enroll", port = 30080 }
    dashboard  = { suffix = "dashboard", port = 30081 }
    gateway    = { suffix = "gateway", port = 30082 }
  }
  dev_default_certificate_arn = "arn:aws:acm:${local.dev_region}:${local.dev_account_id}:certificate/${local.dev_certificates.default}"
}

resource "aws_lb" "dev" {
  name                       = "soma-376-dev-eks"
  load_balancer_type         = "application"
  internal                   = false
  security_groups            = [aws_security_group.dev["alb"].id]
  subnets                    = [for subnet in aws_subnet.public : subnet.id]
  enable_deletion_protection = false
  tags                       = local.dev_tags
}

resource "aws_lb_target_group" "dev" {
  for_each             = local.dev_target_groups
  name                 = "soma-376-dev-eks-${each.value.suffix}-v"
  port                 = each.value.port
  protocol             = "HTTP"
  target_type          = "instance"
  vpc_id               = aws_vpc.dev.id
  deregistration_delay = 60
  health_check {
    path    = "/api/v1/healthz"
    port    = "traffic-port"
    matcher = "200"
  }
  tags = merge(local.dev_tags, { "pulsemetry:eks-cluster" = local.dev_cluster })
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.dev.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-Res-2021-06"
  certificate_arn   = local.dev_default_certificate_arn
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Not Found"
      status_code  = "404"
    }
  }
}

resource "aws_lb_listener" "redirect" {
  count             = local.dev_profile.context.devHttpRedirectEnabled ? 1 : 0
  load_balancer_arn = aws_lb.dev.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      protocol    = "HTTPS"
      port        = tostring(aws_lb_listener.https.port)
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener_certificate" "additional" {
  for_each        = toset(local.dev_certificates.additional)
  listener_arn    = aws_lb_listener.https.arn
  certificate_arn = "arn:aws:acm:${local.dev_region}:${local.dev_account_id}:certificate/${each.key}"
}

resource "aws_lb_listener_rule" "dev" {
  for_each     = { for rule in local.dev_alb_rules : tostring(rule.priority) => rule }
  listener_arn = aws_lb_listener.https.arn
  priority     = each.value.priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.dev[each.value.target].arn
  }

  condition {
    path_pattern {
      values       = each.value.paths
      regex_values = each.value.regex_paths
    }
  }

  dynamic "condition" {
    for_each = each.value.method == null ? [] : [each.value.method]
    content {
      http_request_method {
        values = [condition.value]
      }
    }
  }

  dynamic "condition" {
    for_each = each.value.preflight_method == null ? [] : [each.value.preflight_method]
    content {
      http_header {
        http_header_name = "Access-Control-Request-Method"
        values           = [condition.value]
      }
    }
  }

  tags = local.dev_tags
}

resource "aws_wafv2_web_acl" "dev" {
  name  = "soma-376-dev"
  scope = "REGIONAL"
  tags  = local.dev_tags

  default_action {
    allow {}
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "soma-376-dev"
    sampled_requests_enabled   = false
  }

  data_protection_config {
    data_protection {
      action = "SUBSTITUTION"
      field {
        field_type = "SINGLE_HEADER"
        field_keys = ["authorization", "cookie", "x-admin-token"]
      }
    }
    data_protection {
      action = "SUBSTITUTION"
      field {
        field_type = "QUERY_STRING"
      }
    }
  }

  # 중첩된 scope-down/label 조건은 AWS API 형식으로 공급한다.
  rule_json = file("${path.module}/waf-rules.json")
}

resource "aws_wafv2_web_acl_association" "dev" {
  resource_arn = aws_lb.dev.arn
  web_acl_arn  = aws_wafv2_web_acl.dev.arn
}

resource "aws_cloudwatch_log_group" "waf" {
  name              = "aws-waf-logs-soma-376-dev"
  retention_in_days = 14
  tags              = local.dev_tags
}

resource "aws_wafv2_web_acl_logging_configuration" "dev" {
  resource_arn            = aws_wafv2_web_acl.dev.arn
  log_destination_configs = [aws_cloudwatch_log_group.waf.arn]

  dynamic "redacted_fields" {
    for_each = toset(["authorization", "cookie", "x-admin-token"])
    content {
      single_header {
        name = redacted_fields.value
      }
    }
  }
  redacted_fields {
    query_string {}
  }

  logging_filter {
    default_behavior = "DROP"
    filter {
      behavior    = "KEEP"
      requirement = "MEETS_ANY"
      dynamic "condition" {
        for_each = toset(["BLOCK", "COUNT", "EXCLUDED_AS_COUNT"])
        content {
          action_condition {
            action = condition.value
          }
        }
      }
    }
  }
}
