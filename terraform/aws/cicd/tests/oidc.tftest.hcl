mock_provider "aws" {
  override_during = plan
  mock_resource "aws_iam_openid_connect_provider" {
    defaults = {
      arn = "arn:aws:iam::000000000000:oidc-provider/token.actions.githubusercontent.com"
    }
  }
}

run "create_github_provider" {
  command = plan

  assert {
    condition = (
      length(aws_iam_openid_connect_provider.github) == 1 &&
      contains(aws_iam_openid_connect_provider.github[0].client_id_list, "sts.amazonaws.com") &&
      length(aws_iam_role.deploy) == 8 &&
      length(aws_iam_role_policy.deploy) == 7
    )
    error_message = "GitHub OIDC 공급자 하나, 역할 8개, 정책 7개가 있어야 합니다."
  }

  assert {
    condition = (
      !contains(keys(aws_iam_role_policy.deploy), "AiTelemetryPipelineDevDeployRoleArn") &&
      contains(flatten([for s in jsondecode(aws_iam_role_policy.deploy["PulsemetryBackendDevDeployRoleArn"].policy).Statement : flatten([s.Action])]), "ecr:GetDownloadUrlForLayer")
    )
    error_message = "기존 dev 역할의 빈 권한과 이미지 검증 권한을 유지해야 합니다."
  }
}

run "reference_github_provider" {
  command = plan

  variables {
    github_oidc_provider_arn = "arn:aws:iam::000000000000:oidc-provider/token.actions.githubusercontent.com"
  }

  assert {
    condition = (
      length(aws_iam_openid_connect_provider.github) == 0 &&
      alltrue([
        for role in aws_iam_role.deploy :
        jsondecode(role.assume_role_policy).Statement[0].Principal.Federated == var.github_oidc_provider_arn &&
        jsondecode(role.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
      ]) &&
      jsondecode(aws_iam_role.deploy["GitOpsPromotionRoleArn"].assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] ==
      "repo:soma-376@297555253/pulsemetry-backend@1325324450:environment:dev-gitops"
    )
    error_message = "기존 공급자 참조, aud와 저장소의 immutable subject를 유지해야 합니다."
  }
}
