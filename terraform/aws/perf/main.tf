variable "bundle_dir" {
  description = "package.ts가 생성한 perf 배포 묶음의 경로"
  type        = string
}

variable "asset_bucket" {
  description = "perf와 같은 리전에서 배포 파일을 보관하는 기존 S3 버킷"
  type        = string
}

variable "cloudformation_role_arn" {
  description = "CloudFormation 스택 실행 역할 ARN"
  type        = string
  default     = null
}

data "aws_caller_identity" "perf" {}

locals {
  bundle = jsondecode(file("${var.bundle_dir}/bundle.json"))
  stacks = local.bundle.stacks
}

resource "terraform_data" "bundle" {
  input = local.bundle.provenance

  lifecycle {
    precondition {
      condition = (
        local.bundle.schemaVersion == 1 &&
        local.bundle.account == data.aws_caller_identity.perf.account_id &&
        local.bundle.region == var.region &&
        local.bundle.assetBucket == var.asset_bucket
      )
      error_message = "perf 배포 묶음의 버전, 계정, 리전 및 artifact 버킷이 일치해야 합니다."
    }
  }
}

resource "aws_s3_object" "bundle" {
  for_each = local.bundle.assets

  bucket       = var.asset_bucket
  key          = each.key
  source       = "${var.bundle_dir}/${each.value.filename}"
  source_hash  = each.value.sha256
  content_type = each.value.contentType

  depends_on = [terraform_data.bundle]

  lifecycle {
    precondition {
      condition     = filesha256("${var.bundle_dir}/${each.value.filename}") == each.value.sha256
      error_message = "perf 배포 묶음의 파일 해시가 일치해야 합니다."
    }
  }
}

locals {
  stack_inputs = {
    for name, stack in local.stacks : name => {
      name         = name
      tags         = stack.tags
      template_url = "https://s3.${var.region}.amazonaws.com/${var.asset_bucket}/${aws_s3_object.bundle[stack.template].key}"
    }
  }
}

module "guardrail" {
  source   = "./stack"
  for_each = { for name, stack in local.stack_inputs : name => stack if name == "PerfGuardrailStack" }

  stack    = each.value
  role_arn = var.cloudformation_role_arn

  # Lambda 코드 ZIP도 스택 생성 전에 게시한다.
  depends_on = [aws_s3_object.bundle]
}

module "evidence" {
  source = "./stack"

  stack    = local.stack_inputs.PerfEvidenceStack
  role_arn = var.cloudformation_role_arn

  depends_on = [module.guardrail, aws_s3_object.bundle]
}

module "network" {
  source = "./stack"

  stack    = local.stack_inputs.PerfNetworkStack
  role_arn = var.cloudformation_role_arn

  depends_on = [module.guardrail, aws_s3_object.bundle]
}

module "data" {
  source = "./stack"

  stack    = local.stack_inputs.PerfDataStack
  role_arn = var.cloudformation_role_arn

  depends_on = [module.network]
}

module "eks" {
  source = "./stack"

  stack    = local.stack_inputs.PerfEksStack
  role_arn = var.cloudformation_role_arn

  depends_on = [module.data, module.evidence]
}

module "edge" {
  source   = "./stack"
  for_each = { for name, stack in local.stack_inputs : name => stack if name == "PerfEdgeStack" }

  stack    = each.value
  role_arn = var.cloudformation_role_arn

  depends_on = [module.network]
}

locals {
  deployed_stacks = merge(
    module.guardrail,
    module.edge,
    {
      PerfEvidenceStack = module.evidence
      PerfNetworkStack  = module.network
      PerfDataStack     = module.data
      PerfEksStack      = module.eks
    },
  )
}

output "stack_ids" {
  description = "실제 CloudFormation 스택 ID"
  value       = { for name, stack in local.deployed_stacks : name => stack.id }
}

output "stack_outputs" {
  description = "기존 CloudFormation 출력 이름을 보존한 스택별 출력"
  value       = { for name, stack in local.deployed_stacks : name => stack.outputs }
}

output "provenance" {
  description = "합성 프로필 및 perf 배포 파라미터"
  value       = terraform_data.bundle.output
}
