mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "000000000000"
    }
  }
}

run "maps_assembly_to_cloudformation" {
  command = plan

  assert {
    condition     = toset(keys(output.stack_ids)) == toset(keys(local.stacks))
    error_message = "Terraform의 실제 CloudFormation 스택 주소가 assembly와 일치해야 합니다."
  }

  assert {
    condition = alltrue([
      for name, stack in local.stacks :
      endswith(local.stack_inputs[name].template_url, "/${var.asset_bucket}/${stack.template}")
    ])
    error_message = "CloudFormation 스택은 묶음에 포함된 S3 템플릿을 사용해야 합니다."
  }
}
