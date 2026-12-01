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
    cloudformation = var.emulator_endpoint
    s3             = var.emulator_endpoint
    sts            = var.emulator_endpoint
  }
}
