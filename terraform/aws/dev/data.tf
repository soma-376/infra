# RDS 비밀번호와 기존 SecretTargetAttachment는 CloudFormation이 처리한다.
# Terraform에는 Secret ARN과 데이터베이스 endpoint만 공급한다.
resource "aws_cloudformation_stack" "generated_secrets" {
  name          = "soma-376-dev-tf-generated-secrets"
  template_body = file("${path.module}/generated-secrets.json")
  parameters = {
    SubnetIds          = join(",", [for subnet in aws_subnet.public : subnet.id])
    RdsSecurityGroupId = aws_security_group.dev["rds"].id
  }
  tags = local.dev_tags
}

locals {
  dev_data_outputs = aws_cloudformation_stack.generated_secrets.outputs
  dev_s3_buckets = {
    archive     = { id = aws_s3_bucket.archive.id, arn = aws_s3_bucket.archive.arn, expire_days = 7 }
    diagnostics = { id = aws_s3_bucket.diagnostics.id, arn = aws_s3_bucket.diagnostics.arn, expire_days = 14 }
  }
  dev_secret_metadata = {
    management_response = {
      name        = "soma-376/dev/management/response-encryption-key"
      description = "Versioned AES-256 key for dev enrollment."
    }
    mail_encryption = {
      name        = "soma-376/dev/mail/encryption-key"
      description = "Versioned AES-256 key for dev enrollment."
    }
    user_jwt_private = {
      name        = "soma-376/dev/user-jwt/private-key"
      description = "Versioned PKCS8 private key for dev user JWT signing."
    }
    user_jwt_public = {
      name        = "soma-376/dev/user-jwt/public-keys"
      description = "Versioned public key ring for dev user JWT verification."
    }
    telemetry_jwt_private = {
      name        = "soma-376/dev/telemetry-jwt/private-key"
      description = "Versioned PKCS8 private key for dev telemetry JWT signing."
    }
    telemetry_jwt_public = {
      name        = "soma-376/dev/telemetry-jwt/public-keys"
      description = "Versioned public key ring for dev telemetry JWT verification."
    }
  }
}

resource "aws_secretsmanager_secret" "metadata" {
  for_each    = local.dev_secret_metadata
  name        = each.value.name
  description = each.value.description
  tags        = local.dev_tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_secretsmanager_secret" "oidc" {
  for_each    = toset(local.dev_profile.context.devOidcClientKeys)
  name        = "soma-376/dev/oidc/clients/${each.value}"
  description = "Versioned client secret for dev enrollment OIDC."
  tags        = local.dev_tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_sesv2_email_identity" "dev" {
  email_identity = "pulsemetry.co.kr"

  dkim_signing_attributes {
    next_signing_key_length = "RSA_2048_BIT"
  }

  tags = local.dev_tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket" "archive" {
  provider      = aws.s3
  bucket_prefix = "soma-376-dev-archive-"
  force_destroy = true
  tags          = merge(local.dev_tags, { "aws-cdk:auto-delete-objects" = "true" })
}

resource "aws_s3_bucket" "diagnostics" {
  provider      = aws.s3
  bucket_prefix = "soma-376-dev-diagnostics-"
  tags          = local.dev_tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "dev" {
  provider                = aws.s3
  for_each                = local.dev_s3_buckets
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "dev" {
  provider = aws.s3
  for_each = local.dev_s3_buckets
  bucket   = each.value.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "s3:*"
      Effect    = "Deny"
      Principal = "*"
      Resource  = [each.value.arn, "${each.value.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

resource "aws_s3_bucket_lifecycle_configuration" "dev" {
  provider = aws.s3
  for_each = local.dev_s3_buckets
  bucket   = each.value.id
  rule {
    id     = "retention"
    status = "Enabled"
    filter {}

    expiration {
      days = each.value.expire_days
    }

    dynamic "abort_incomplete_multipart_upload" {
      for_each = each.key == "diagnostics" ? [1] : []
      content {
        days_after_initiation = abort_incomplete_multipart_upload.value
      }
    }
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "diagnostics" {
  provider = aws.s3
  bucket   = aws_s3_bucket.diagnostics.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

locals {
  dev_relay = {
    db = {
      ami            = "ami-012bcb5c12dcf8e43"
      security_group = "db-relay"
      tag_name       = "DevDataStack/DbRelay/Instance"
    }
    eks = {
      ami            = "ami-0be86884078364464"
      security_group = "eks-relay"
      tag_name       = "DevEksStack/Relay/Instance"
    }
  }
}

resource "aws_iam_instance_profile" "relay" {
  for_each = local.dev_relay
  name     = "soma-376-dev-${each.key}-relay"
  role     = aws_iam_role.dev["${each.key}-relay"].name
  tags     = local.dev_tags
}

resource "aws_instance" "relay" {
  for_each                    = local.dev_relay
  ami                         = each.value.ami
  instance_type               = "t4g.micro"
  subnet_id                   = aws_subnet.public["primary"].id
  vpc_security_group_ids      = [aws_security_group.dev[each.value.security_group].id]
  associate_public_ip_address = true
  iam_instance_profile        = aws_iam_instance_profile.relay[each.key].name

  root_block_device {
    delete_on_termination = true
    encrypted             = true
    volume_size           = 8
    volume_type           = "gp3"
  }

  metadata_options {
    http_tokens = "required"
  }

  user_data = "#!/bin/bash\nset -euo pipefail\nsystemctl enable --now amazon-ssm-agent"
  tags      = merge(local.dev_tags, { Name = each.value.tag_name })
  depends_on = [
    aws_iam_role_policy_attachment.dev["db-relay/AmazonSSMManagedInstanceCore"],
    aws_iam_role_policy_attachment.dev["eks-relay/AmazonSSMManagedInstanceCore"],
    aws_route.public,
  ]
}

locals {
  dev_session_docs = jsondecode(file("${path.module}/ssm-sessions.json"))
  dev_session_hosts = {
    postgres   = local.dev_data_outputs.RdsEndpoint
    clickhouse = "{{ host }}"
    eks        = split("/", aws_eks_cluster.dev.endpoint)[2]
  }
}

resource "aws_ssm_document" "relay" {
  for_each        = local.dev_session_docs
  name            = each.value.name
  document_format = "JSON"
  document_type   = "Session"
  content = jsonencode(merge(each.value.content, {
    properties = merge(each.value.content.properties, {
      host = local.dev_session_hosts[each.key]
    })
  }))
  tags = local.dev_tags
}
