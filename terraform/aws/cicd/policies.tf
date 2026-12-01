locals {
  ecr_namespace = "arn:aws:ecr:${var.region}:${local.account_id}:repository/soma-376"
  iam_roles     = "arn:aws:iam::${local.account_id}:role"
  dev_stacks = [
    for name in ["DevDataStack", "DevEdgeStack", "DevEksStack", "DevNetworkStack"] :
    "arn:aws:cloudformation:ap-northeast-2:${local.account_id}:stack/${name}/*"
  ]
  ecr_auth = {
    Action = "ecr:GetAuthorizationToken", Resource = "*"
  }
  ecr_push = [
    "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:CompleteLayerUpload",
    "ecr:InitiateLayerUpload", "ecr:PutImage", "ecr:UploadLayerPart",
  ]
  app_policies = {
    for output, app in local.app_roles : output => concat(
      [for grant in [
        merge(local.ecr_auth, { Sid = "EcrAuth" }),
        {
          Sid = "EcrPush"
          Action = concat(local.ecr_push, output == "PulsemetryBackendDevDeployRoleArn" ?
          ["ecr:GetDownloadUrlForLayer"] : [])
          Resource = [for repo in app.ecr : "${local.ecr_namespace}/${repo}"]
        },
      ] : grant if length(app.ecr) > 0],
      [for service in app.ecs : {
        Sid      = "EcsForceDeploy"
        Action   = ["ecs:DescribeServices", "ecs:UpdateService"]
        Resource = "arn:aws:ecs:${var.region}:${local.account_id}:service/soma-376-prod/${service}"
      }],
    ) if length(app.ecr) + length(app.ecs) > 0
  }
  dev_read = [
    {
      Sid      = "DevStackRead"
      Action   = ["cloudformation:DescribeStacks", "cloudformation:GetTemplate"]
      Resource = local.dev_stacks
    },
    {
      Sid      = "LegacyApplicationStackPresence"
      Action   = "cloudformation:DescribeStacks"
      Resource = "arn:aws:cloudformation:ap-northeast-2:${local.account_id}:stack/DevApplicationStack/*"
    },
    {
      Sid       = "SeoulAvailabilityZones"
      Action    = "ec2:DescribeAvailabilityZones"
      Resource  = "*"
      Condition = { StringEquals = { "aws:RequestedRegion" = "ap-northeast-2" } }
    },
  ]
  policy_names = {
    PulsemetryBackendDevDeployRoleArn    = "PulsemetryBackendDevDeployRoleDefaultPolicy97B8110C"
    AiTelemetryPipelineProdDeployRoleArn = "AiTelemetryPipelineProdDeployRoleDefaultPolicyDB590776"
    PulsemetryBackendProdDeployRoleArn   = "PulsemetryBackendProdDeployRoleDefaultPolicyE80D85F8"
    InfraDevDiffRoleArn                  = "InfraDevDiffRoleDefaultPolicyD148A80F"
    InfraDevDeployRoleArn                = "InfraDevDeployRoleDefaultPolicyEF454AA7"
    PulsemetryLandingProdDeployRoleArn   = "PulsemetryLandingProdDeployRoleDefaultPolicy32DE0D77"
    GitOpsPromotionRoleArn               = "BackendGitOpsPromotionRoleDefaultPolicy622A5BF4"
  }
  statements = merge(local.app_policies, {
    InfraDevDiffRoleArn = local.dev_read
    InfraDevDeployRoleArn = concat(local.dev_read, [
      {
        Sid      = "DevStackDeploymentEvents"
        Action   = "cloudformation:DescribeStackEvents"
        Resource = local.dev_stacks
      },
      {
        Sid      = "GeneratedValuesReader"
        Action   = "sts:AssumeRole"
        Resource = "${local.iam_roles}/soma-376-dev-eks-values-reader"
      },
      {
        Sid      = "ManualKafkaOperator"
        Action   = "sts:AssumeRole"
        Resource = "${local.iam_roles}/soma-376-dev-eks-operator"
      },
      {
        Sid    = "ExistingBootstrapRoles"
        Action = "sts:AssumeRole"
        Resource = [
          for purpose in ["deploy", "file-publishing", "lookup"] :
          "${local.iam_roles}/cdk-hnb659fds-${purpose}-role-${local.account_id}-ap-northeast-2"
        ]
      },
    ])
    PulsemetryLandingProdDeployRoleArn = [
      {
        Sid      = "LandingBucketList", Action = "s3:ListBucket"
        Resource = "arn:aws:s3:::pulsemetry-landing-prod"
      },
      {
        Sid      = "LandingObjectsWrite", Action = ["s3:DeleteObject", "s3:PutObject"]
        Resource = "arn:aws:s3:::pulsemetry-landing-prod/*"
      },
      {
        Sid      = "LandingCdnInvalidation", Action = "cloudfront:CreateInvalidation"
        Resource = "arn:aws:cloudfront::${local.account_id}:distribution/EQE94IEKI2ZPY"
      },
    ]
    GitOpsPromotionRoleArn = [
      {
        Action   = ["ecr:BatchGetImage", "ecr:DescribeImages", "ecr:GetDownloadUrlForLayer"]
        Resource = [for repo in local.app_roles.PulsemetryBackendDevDeployRoleArn.ecr : "${local.ecr_namespace}/${repo}"]
      },
      local.ecr_auth,
      {
        Action   = "sts:AssumeRole"
        Resource = "${local.iam_roles}/soma-376-dev-eks-delivery-observer"
      },
    ]
  })
}

resource "aws_iam_role_policy" "deploy" {
  for_each = local.policy_names
  name     = each.value
  role     = aws_iam_role.deploy[each.key].name
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [for statement in local.statements[each.key] : merge({ Effect = "Allow" }, statement)]
  })
}
