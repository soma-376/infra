terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

variable "stack" {
  type = object({
    name         = string
    tags         = map(string)
    template_url = string
  })
}

variable "role_arn" {
  type = string
}

resource "aws_cloudformation_stack" "this" {
  name         = var.stack.name
  template_url = var.stack.template_url
  tags         = var.stack.tags
  iam_role_arn = var.role_arn
  capabilities = ["CAPABILITY_NAMED_IAM"]
}

output "id" {
  value = aws_cloudformation_stack.this.id
}

output "outputs" {
  value = aws_cloudformation_stack.this.outputs
}
