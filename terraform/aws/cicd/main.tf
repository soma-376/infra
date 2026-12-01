variable "github_oidc_provider_arn" {
  description = "AWS Emulator에 생성된 기존 GitHub OIDC provider ARN. 생략하면 생성한다."
  type        = string
  default     = null

  validation {
    condition     = var.github_oidc_provider_arn == null || var.github_oidc_provider_arn == "arn:aws:iam::000000000000:oidc-provider/token.actions.githubusercontent.com"
    error_message = "에뮬레이터 계정의 GitHub OIDC provider ARN을 지정해야 합니다."
  }
}

locals {
  account_id = "000000000000"
  issuer     = "token.actions.githubusercontent.com"
  audience   = "sts.amazonaws.com"
  repo_base  = "repo:soma-376@297555253"
  tags       = { Org = "soma-376", Env = "cicd", ManagedBy = "cdk" }

  oidc_arn = coalesce(var.github_oidc_provider_arn, one(aws_iam_openid_connect_provider.github[*].arn))
  app_roles = {
    AiTelemetryPipelineDevDeployRoleArn = {
      repo = "ai-telemetry-pipeline", id = "1309872274", branch = "develop", env = "dev"
      ecr  = [], ecs = []
    }
    PulsemetryBackendDevDeployRoleArn = {
      repo = "pulsemetry-backend", id = "1325324450", branch = "develop", env = "dev"
      ecr  = ["dashboard-api", "enrollment-api", "telemetry-gateway", "telemetry-ingest"], ecs = []
    }
    AiTelemetryPipelineProdDeployRoleArn = {
      repo = "ai-telemetry-pipeline", id = "1309872274", branch = "main", env = "prod"
      ecr  = ["post-processor"], ecs = ["collector"]
    }
    PulsemetryBackendProdDeployRoleArn = {
      repo = "pulsemetry-backend", id = "1325324450", branch = "main", env = "prod"
      ecr  = ["api-server", "batch-processor"], ecs = ["dashboard"]
    }
  }
  roles = merge(
    { for output, app in local.app_roles : output => {
      name        = "github-deploy-${app.repo}-${app.env}"
      description = "Deploy role for soma-376/${app.repo} on branch ${app.branch} targeting ${app.env} (ADR-0024)"
      subject     = "${local.repo_base}/${app.repo}@${app.id}:ref:refs/heads/${app.branch}"
    } },
    {
      InfraDevDiffRoleArn = {
        name        = "soma-376-infra-dev-diff"
        description = "GitHub Actions role for infra dev CloudFormation read-only diff (ADR-0044)"
        subject = [
          "${local.repo_base}/infra@1310491235:environment:infra-dev-pr-plan",
          "${local.repo_base}/infra@1310491235:environment:infra-dev-plan",
        ]
      }
      InfraDevDeployRoleArn = {
        name        = "soma-376-infra-dev-deploy"
        description = "GitHub Actions role for infra dev CloudFormation approved deployment (ADR-0044)"
        subject     = ["${local.repo_base}/infra@1310491235:environment:infra-dev-deploy"]
      }
      PulsemetryLandingProdDeployRoleArn = {
        name        = "github-deploy-pulsemetry-landing-prod"
        description = "Deploy role for soma-376/pulsemetry-landing on branch main to S3 and CloudFront (ADR-0060)"
        subject     = "${local.repo_base}/pulsemetry-landing@1444074394:ref:refs/heads/main"
      }
      GitOpsPromotionRoleArn = {
        name        = "soma-376-backend-dev-gitops"
        description = "Backend dev GitOps promotion and read-only deployment observation"
        subject     = "${local.repo_base}/pulsemetry-backend@1325324450:environment:dev-gitops"
      }
    },
  )
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = var.github_oidc_provider_arn == null ? 1 : 0
  url            = "https://${local.issuer}"
  client_id_list = [local.audience]
  tags           = local.tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_iam_role" "deploy" {
  for_each             = local.roles
  name                 = each.value.name
  description          = each.value.description
  max_session_duration = 3600
  tags                 = local.tags
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = local.oidc_arn }
      Condition = {
        StringEquals = {
          "${local.issuer}:aud" = local.audience
          "${local.issuer}:sub" = each.value.subject
        }
      }
    }]
  })
}

output "deploy_role_arns" {
  description = "기존 DeployStack 출력 키를 사용하는 역할 ARN"
  value       = { for output, role in aws_iam_role.deploy : output => role.arn }
}
