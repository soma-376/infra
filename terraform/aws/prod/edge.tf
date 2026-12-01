variable "certificate_arn" {
  description = "기존 ACM 인증서 ARN이다. null이면 HTTP 모드를 사용한다."
  type        = string
  default     = null
  validation {
    condition     = var.certificate_arn == null || can(regex("^arn:aws:acm:[^:]+:[0-9]{12}:certificate/[^/]+$", var.certificate_arn))
    error_message = "ACM 인증서 ARN을 지정하거나 생략해야 한다."
  }
}

variable "domain_name" {
  description = "Cognito 콜백에서 사용하는 외부 DNS 이름이다."
  type        = string
  default     = null
}

variable "cognito_domain_prefix" {
  description = "Cognito 호스팅 도메인 접두사다."
  type        = string
  default     = "soma-376-mvp-auth"
}

locals {
  https = var.certificate_arn != null
  alb_routes = {
    collector = { priority = 1, port = 4318, path = "/v1/*" }
    dashboard = { priority = 2, port = 8080, path = "/api/*" }
  }
  cognito_issuer = "https://cognito-idp.${var.region}.amazonaws.com/${aws_cognito_user_pool.prod.id}"
}

resource "aws_lb" "prod" {
  name                       = "soma-376-prod"
  load_balancer_type         = "application"
  internal                   = false
  security_groups            = [aws_security_group.prod["alb"].id]
  subnets                    = [aws_subnet.prod["public-1"].id, aws_subnet.prod["public-2"].id]
  drop_invalid_header_fields = false
  tags                       = local.tags
  depends_on                 = [aws_route.public, aws_route_table_association.prod]
}

resource "aws_lb_target_group" "prod" {
  for_each    = local.alb_routes
  name        = "soma-376-prod-${each.key}"
  vpc_id      = aws_vpc.prod.id
  port        = each.value.port
  protocol    = "HTTP"
  target_type = "ip"
  health_check {
    path    = "/"
    matcher = "200-404"
  }
  tags = local.tags
}

resource "aws_cognito_user_pool" "prod" {
  name = "soma-376-prod"
  admin_create_user_config {
    allow_admin_create_user_only = true
  }
  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_phone_number"
      priority = 1
    }
    recovery_mechanism {
      name     = "verified_email"
      priority = 2
    }
  }
  verification_message_template {
    default_email_option = "CONFIRM_WITH_CODE"
    email_message        = "The verification code to your new account is {####}"
    email_subject        = "Verify your new account"
    sms_message          = "The verification code to your new account is {####}"
  }
  tags = local.tags
}

resource "aws_cognito_user_pool_domain" "prod" {
  domain       = var.cognito_domain_prefix
  user_pool_id = aws_cognito_user_pool.prod.id
}

# 생성된 Cognito client secret을 state에 저장하지 않도록 client ID만 출력한다.
resource "aws_cloudformation_stack" "cognito_client" {
  name = "soma-376-prod-cognito-client"
  template_body = jsonencode({
    Resources = {
      Client = {
        Type = "AWS::Cognito::UserPoolClient"
        Properties = {
          UserPoolId                      = aws_cognito_user_pool.prod.id
          GenerateSecret                  = true
          AllowedOAuthFlows               = ["code"]
          AllowedOAuthFlowsUserPoolClient = true
          AllowedOAuthScopes              = ["openid", "email"]
          CallbackURLs                    = ["https://${coalesce(var.domain_name, aws_lb.prod.dns_name)}/oauth2/idpresponse"]
          SupportedIdentityProviders      = ["COGNITO"]
        }
      }
    }
    Outputs = { ClientId = { Value = { Ref = "Client" } } }
  })
  tags = local.tags
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.prod.arn
  protocol          = "HTTP"
  port              = 80
  default_action {
    type = local.https ? "redirect" : "fixed-response"
    dynamic "redirect" {
      for_each = local.https ? [1] : []
      content {
        protocol    = "HTTPS"
        port        = "443"
        status_code = "HTTP_301"
      }
    }
    dynamic "fixed_response" {
      for_each = local.https ? [] : [1]
      content {
        content_type = "text/plain"
        message_body = "Not Found"
        status_code  = "404"
      }
    }
  }
  tags = local.tags
}

resource "aws_lb_listener" "https" {
  count             = local.https ? 1 : 0
  load_balancer_arn = aws_lb.prod.arn
  protocol          = "HTTPS"
  port              = 443
  certificate_arn   = var.certificate_arn
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-PQ-2025-09"
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Not Found"
      status_code  = "404"
    }
  }
  tags = local.tags
}

resource "aws_lb_listener_rule" "prod" {
  for_each     = local.alb_routes
  listener_arn = local.https ? aws_lb_listener.https[0].arn : aws_lb_listener.http.arn
  priority     = each.value.priority
  condition {
    path_pattern {
      values = [each.value.path]
    }
  }
  dynamic "action" {
    for_each = local.https && each.key == "collector" ? [1] : []
    content {
      type  = "jwt-validation"
      order = 1
      jwt_validation {
        issuer        = local.cognito_issuer
        jwks_endpoint = "${local.cognito_issuer}/.well-known/jwks.json"
      }
    }
  }
  dynamic "action" {
    for_each = local.https && each.key == "dashboard" ? [1] : []
    content {
      type  = "authenticate-cognito"
      order = 1
      authenticate_cognito {
        user_pool_arn       = aws_cognito_user_pool.prod.arn
        user_pool_client_id = aws_cloudformation_stack.cognito_client.outputs.ClientId
        user_pool_domain    = aws_cognito_user_pool_domain.prod.domain
      }
    }
  }
  action {
    type             = "forward"
    order            = local.https ? 2 : 1
    target_group_arn = aws_lb_target_group.prod[each.key].arn
  }
  tags = local.tags
}

resource "aws_cloudfront_origin_access_control" "frontend" {
  name                              = "soma-376-prod-frontend"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "frontend" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  origin {
    domain_name              = aws_s3_bucket.private["frontend"].bucket_regional_domain_name
    origin_id                = "frontend"
    origin_access_control_id = aws_cloudfront_origin_access_control.frontend.id
  }
  default_cache_behavior {
    target_origin_id       = "frontend"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    viewer_protocol_policy = "redirect-to-https"
    cache_policy_id        = "658327ea-f89d-4fab-a63d-7e88639e58f6"
    compress               = true
  }
  custom_error_response {
    error_code         = 403
    response_code      = 200
    response_page_path = "/index.html"
  }
  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }
  viewer_certificate {
    cloudfront_default_certificate = true
  }
  tags = local.tags
}

resource "aws_s3_bucket_policy" "frontend" {
  provider = aws.s3
  bucket   = aws_s3_bucket.private["frontend"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "cloudfront.amazonaws.com" }
      Action    = "s3:GetObject"
      Resource  = "${aws_s3_bucket.private["frontend"].arn}/*"
      Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.frontend.arn } }
    }]
  })
  depends_on = [aws_s3_bucket_public_access_block.private]
}

output "alb_dns_name" {
  value = aws_lb.prod.dns_name
}

output "cloudfront_domain" {
  value = aws_cloudfront_distribution.frontend.domain_name
}

output "user_pool_id" {
  value = aws_cognito_user_pool.prod.id
}

output "user_pool_client_id" {
  value = aws_cloudformation_stack.cognito_client.outputs.ClientId
}
