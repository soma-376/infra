terraform {
  required_version = ">= 1.13.5, < 2.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.68.0"
    }
  }
}

variable "region" {
  type    = string
  default = "ap-northeast-2"
}

variable "emulator_endpoint" {
  description = "AWS Emulator의 로컬 HTTPS endpoint"
  type        = string
  default     = "https://127.0.0.1:9297"

  validation {
    condition     = can(regex("^https://127[.]0[.]0[.]1:[0-9]{1,5}$", var.emulator_endpoint))
    error_message = "AWS Emulator의 루프백 HTTPS endpoint를 지정해야 합니다."
  }
}

provider "aws" {
  region                  = var.region
  allowed_account_ids     = ["000000000000"]
  skip_metadata_api_check = true
  s3_use_path_style       = true

  endpoints {
    acm              = var.emulator_endpoint
    appautoscaling   = var.emulator_endpoint
    autoscaling      = var.emulator_endpoint
    cloudformation   = var.emulator_endpoint
    cloudfront       = var.emulator_endpoint
    cognitoidp       = var.emulator_endpoint
    ec2              = var.emulator_endpoint
    ecs              = var.emulator_endpoint
    elbv2            = var.emulator_endpoint
    iam              = var.emulator_endpoint
    logs             = var.emulator_endpoint
    rds              = var.emulator_endpoint
    s3               = var.emulator_endpoint
    servicediscovery = var.emulator_endpoint
    ssm              = var.emulator_endpoint
    sts              = var.emulator_endpoint
  }
}

# S3 provider가 계정 ID를 얻으면 태그 조회에 S3 Control을 사용한다.
# S3 Control의 계정 호스트 접두사는 에뮬레이터 루프백 주소에서 해석되지 않는다.
# 실행 스크립트에서 STS 계정을 확인하고 이 provider는 루프백 S3만 호출한다.
provider "aws" {
  alias                       = "s3"
  region                      = var.region
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  skip_credentials_validation = true
  s3_use_path_style           = true

  endpoints {
    s3 = var.emulator_endpoint
  }
}
