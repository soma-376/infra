locals {
  dev_iam_roles = {
    "db-relay" = {
      "name"             = "soma-376-dev-db-relay"
      "description"      = "dev database relay SSM instance role"
      "managed_policies" = ["AmazonSSMManagedInstanceCore"]
      "trust" = {
        "Statement" = [
          {
            "Action" = "sts:AssumeRole"
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "ec2.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "db-operator" = {
      "name"             = "soma-376-dev-db-operator"
      "description"      = "dev database operator role for restricted SSM tunnels"
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = "sts:AssumeRole"
            "Effect" = "Allow"
            "Principal" = {
              "AWS" = "arn:aws:iam::${local.dev_account_id}:root"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "eks-cluster" = {
      "name"        = "soma-376-dev-eks-cluster"
      "description" = "dev EKS Auto Mode cluster service role"
      "managed_policies" = [
        "AmazonEKSClusterPolicy",
        "AmazonEKSComputePolicy",
        "AmazonEKSBlockStoragePolicyV2",
        "AmazonEKSNetworkingPolicy",
        "AmazonEKSLoadBalancingPolicy",
      ]
      "trust" = {
        "Statement" = [
          {
            "Action" = ["sts:AssumeRole", "sts:TagSession"]
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "eks.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "eks-node" = {
      "name"        = "soma-376-dev-eks-node"
      "description" = "dev EKS Auto Mode node role"
      "managed_policies" = [
        "AmazonEKSWorkerNodeMinimalPolicy",
        "AmazonEC2ContainerRegistryPullOnly",
      ]
      "trust" = {
        "Statement" = [
          {
            "Action" = "sts:AssumeRole"
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "ec2.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "eks-operator" = {
      "name"             = "soma-376-dev-eks-operator"
      "description"      = "dev EKS operator role for kubectl and Helm"
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = "sts:AssumeRole"
            "Effect" = "Allow"
            "Principal" = {
              "AWS" = "arn:aws:iam::${local.dev_account_id}:root"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "eks-relay" = {
      "name"             = "soma-376-dev-eks-relay"
      "description"      = "dev EKS API relay SSM instance role"
      "managed_policies" = ["AmazonSSMManagedInstanceCore"]
      "trust" = {
        "Statement" = [
          {
            "Action" = "sts:AssumeRole"
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "ec2.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "eks-values-reader" = {
      "name"             = "soma-376-dev-eks-values-reader"
      "description"      = "dev EKS metadata reader for generated Helm values"
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = "sts:AssumeRole"
            "Effect" = "Allow"
            "Principal" = {
              "AWS" = "arn:aws:iam::${local.dev_account_id}:role/soma-376-infra-dev-deploy"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "eks-delivery-observer" = {
      "name"             = "soma-376-dev-eks-delivery-observer"
      "description"      = "Read-only dev GitOps EKS observer"
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = "sts:AssumeRole"
            "Effect" = "Allow"
            "Principal" = {
              "AWS" = "arn:aws:iam::${local.dev_account_id}:role/soma-376-backend-dev-gitops"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "eks-lbc" = {
      "name"             = "soma-376-dev-eks-lbc"
      "description"      = "Register dev EKS targets in infra-managed target groups only"
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = ["sts:AssumeRole", "sts:TagSession"]
            "Condition" = {
              "StringEquals" = {
                "aws:RequestTag/eks-cluster-arn"            = "arn:aws:eks:${local.dev_region}:${local.dev_account_id}:cluster/${local.dev_cluster}"
                "aws:RequestTag/kubernetes-namespace"       = "kube-system"
                "aws:RequestTag/kubernetes-service-account" = "aws-load-balancer-controller"
              }
            }
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "pods.eks.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "enrollment" = {
      "name"             = "soma-376-dev-enrollment"
      "description"      = "Dev EKS Pod Identity for enrollment-api"
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = ["sts:AssumeRole", "sts:TagSession"]
            "Condition" = {
              "StringEquals" = {
                "aws:RequestTag/eks-cluster-name"           = local.dev_cluster
                "aws:RequestTag/kubernetes-namespace"       = "pulsemetry-dev"
                "aws:RequestTag/kubernetes-service-account" = "enrollment-api"
              }
            }
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "pods.eks.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "telemetry-ingest" = {
      "name"             = "soma-376-dev-telemetry-ingest"
      "description"      = "Dev EKS Pod Identity for telemetry-ingest"
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = ["sts:AssumeRole", "sts:TagSession"]
            "Condition" = {
              "StringEquals" = {
                "aws:RequestTag/eks-cluster-name"           = local.dev_cluster
                "aws:RequestTag/kubernetes-namespace"       = "pulsemetry-dev"
                "aws:RequestTag/kubernetes-service-account" = "telemetry-ingest"
              }
            }
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "pods.eks.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "dashboard" = {
      "name"             = "soma-376-dev-dashboard"
      "description"      = "Dev EKS Pod Identity for dashboard-api"
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = ["sts:AssumeRole", "sts:TagSession"]
            "Condition" = {
              "StringEquals" = {
                "aws:RequestTag/eks-cluster-name"           = local.dev_cluster
                "aws:RequestTag/kubernetes-namespace"       = "pulsemetry-dev"
                "aws:RequestTag/kubernetes-service-account" = "dashboard-api"
              }
            }
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "pods.eks.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "telemetry-gateway" = {
      "name"             = "soma-376-dev-telemetry-gateway"
      "description"      = "Dev EKS Pod Identity for telemetry-gateway"
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = ["sts:AssumeRole", "sts:TagSession"]
            "Condition" = {
              "StringEquals" = {
                "aws:RequestTag/eks-cluster-name"           = local.dev_cluster
                "aws:RequestTag/kubernetes-namespace"       = "pulsemetry-dev"
                "aws:RequestTag/kubernetes-service-account" = "telemetry-gateway"
              }
            }
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "pods.eks.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "fluent-bit" = {
      "name"             = "soma-376-dev-fluent-bit"
      "description"      = "Dev EKS Pod Identity for fluent-bit"
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = ["sts:AssumeRole", "sts:TagSession"]
            "Condition" = {
              "StringEquals" = {
                "aws:RequestTag/eks-cluster-name"           = local.dev_cluster
                "aws:RequestTag/kubernetes-namespace"       = "pulsemetry-dev-logs"
                "aws:RequestTag/kubernetes-service-account" = "fluent-bit"
              }
            }
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "pods.eks.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "grafana" = {
      "name"             = "soma-376-dev-grafana"
      "description"      = null
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = ["sts:AssumeRole", "sts:TagSession"]
            "Condition" = {
              "StringEquals" = {
                "aws:RequestTag/eks-cluster-name"           = local.dev_cluster
                "aws:RequestTag/kubernetes-namespace"       = "pulsemetry-observability"
                "aws:RequestTag/kubernetes-service-account" = "grafana"
              }
            }
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "pods.eks.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
    "events" = {
      "name"             = "soma-376-dev-events"
      "description"      = null
      "managed_policies" = []
      "trust" = {
        "Statement" = [
          {
            "Action" = ["sts:AssumeRole", "sts:TagSession"]
            "Condition" = {
              "StringEquals" = {
                "aws:RequestTag/eks-cluster-name"           = local.dev_cluster
                "aws:RequestTag/kubernetes-namespace"       = "pulsemetry-observability"
                "aws:RequestTag/kubernetes-service-account" = "kubernetes-events"
              }
            }
            "Effect" = "Allow"
            "Principal" = {
              "Service" = "pods.eks.amazonaws.com"
            }
          },
        ]
        "Version" = "2012-10-17"
      }
    }
  }

  dev_iam_policies = {
    "db-operator" = {
      "Statement" = [
        {
          "Action" = "ssm:StartSession"
          "Condition" = {
            "BoolIfExists" = {
              "ssm:SessionDocumentAccessCheck" = "true"
            }
          }
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ec2:${local.dev_region}:${local.dev_account_id}:instance/${aws_instance.relay["db"].id}"
        },
        {
          "Action" = "ssm:StartSession"
          "Effect" = "Allow"
          "Resource" = [
            "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:document/${aws_ssm_document.relay["clickhouse"].name}",
            "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:document/${aws_ssm_document.relay["postgres"].name}",
          ]
        },
        {
          "Action"   = "ssmmessages:OpenDataChannel"
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:session/$${aws:userid}-*"
        },
        {
          "Action" = ["ssm:ResumeSession", "ssm:TerminateSession"]
          "Condition" = {
            "StringEquals" = {
              "ssm:resourceTag/aws:ssmmessages:session-id" = "$${aws:userid}"
              "ssm:resourceTag/aws:ssmmessages:target-id"  = aws_instance.relay["db"].id
            }
          }
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:session/*"
        },
      ]
      "Version" = "2012-10-17"
    }
    "eks-operator" = {
      "Statement" = [
        {
          "Action"   = "eks:DescribeCluster"
          "Effect"   = "Allow"
          "Resource" = aws_eks_cluster.dev.arn
        },
        {
          "Action" = "ssm:StartSession"
          "Condition" = {
            "BoolIfExists" = {
              "ssm:SessionDocumentAccessCheck" = "true"
            }
          }
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ec2:${local.dev_region}:${local.dev_account_id}:instance/${aws_instance.relay["eks"].id}"
        },
        {
          "Action"   = "ssm:StartSession"
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:document/${aws_ssm_document.relay["eks"].name}"
        },
        {
          "Action"   = "ssmmessages:OpenDataChannel"
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:session/$${aws:userid}-*"
        },
        {
          "Action" = ["ssm:ResumeSession", "ssm:TerminateSession"]
          "Condition" = {
            "StringEquals" = {
              "ssm:resourceTag/aws:ssmmessages:session-id" = "$${aws:userid}"
              "ssm:resourceTag/aws:ssmmessages:target-id"  = aws_instance.relay["eks"].id
            }
          }
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:session/*"
        },
        {
          "Action"   = ["s3:GetObject", "s3:PutObject"]
          "Effect"   = "Allow"
          "Resource" = "${aws_s3_bucket.diagnostics.arn}/nodes/*"
        },
      ]
      "Version" = "2012-10-17"
    }
    "eks-values-reader" = {
      "Statement" = [
        {
          "Action"   = "eks:DescribeCluster"
          "Effect"   = "Allow"
          "Resource" = aws_eks_cluster.dev.arn
        },
        {
          "Action" = "ssm:StartSession"
          "Condition" = {
            "BoolIfExists" = {
              "ssm:SessionDocumentAccessCheck" = "true"
            }
          }
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ec2:${local.dev_region}:${local.dev_account_id}:instance/${aws_instance.relay["eks"].id}"
        },
        {
          "Action"   = "ssm:StartSession"
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:document/${aws_ssm_document.relay["eks"].name}"
        },
        {
          "Action"   = "ssmmessages:OpenDataChannel"
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:session/$${aws:userid}-*"
        },
        {
          "Action" = ["ssm:ResumeSession", "ssm:TerminateSession"]
          "Condition" = {
            "StringEquals" = {
              "ssm:resourceTag/aws:ssmmessages:session-id" = "$${aws:userid}"
              "ssm:resourceTag/aws:ssmmessages:target-id"  = aws_instance.relay["eks"].id
            }
          }
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:session/*"
        },
      ]
      "Version" = "2012-10-17"
    }
    "eks-delivery-observer" = {
      "Statement" = [
        {
          "Action"   = "eks:DescribeCluster"
          "Effect"   = "Allow"
          "Resource" = aws_eks_cluster.dev.arn
        },
        {
          "Action" = "ssm:StartSession"
          "Condition" = {
            "BoolIfExists" = {
              "ssm:SessionDocumentAccessCheck" = "true"
            }
          }
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ec2:${local.dev_region}:${local.dev_account_id}:instance/${aws_instance.relay["eks"].id}"
        },
        {
          "Action"   = "ssm:StartSession"
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:document/${aws_ssm_document.relay["eks"].name}"
        },
        {
          "Action" = [
            "ssm:ResumeSession",
            "ssm:TerminateSession",
            "ssmmessages:OpenDataChannel",
          ]
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ssm:${local.dev_region}:${local.dev_account_id}:session/$${aws:userid}-*"
        },
      ]
      "Version" = "2012-10-17"
    }
    "eks-lbc" = {
      "Statement" = [
        {
          "Action" = [
            "ec2:DescribeSecurityGroups",
            "ec2:DescribeVpcs",
            "elasticloadbalancing:DescribeTargetGroups",
            "elasticloadbalancing:DescribeTargetHealth",
          ]
          "Condition" = {
            "StringEquals" = {
              "aws:RequestedRegion" = "${local.dev_region}"
            }
          }
          "Effect"   = "Allow"
          "Resource" = "*"
        },
        {
          "Action" = [
            "elasticloadbalancing:DeregisterTargets",
            "elasticloadbalancing:RegisterTargets",
          ]
          "Condition" = {
            "StringEquals" = {
              "aws:ResourceTag/pulsemetry:eks-cluster" = local.dev_cluster
              "aws:RequestedRegion"                    = "${local.dev_region}"
            }
          }
          "Effect"   = "Allow"
          "Resource" = "arn:aws:elasticloadbalancing:${local.dev_region}:${local.dev_account_id}:targetgroup/soma-376-dev-eks-*/*"
        },
      ]
      "Version" = "2012-10-17"
    }
    "enrollment" = {
      "Statement" = [
        {
          "Action" = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue"]
          "Condition" = {
            "Bool" = {
              "aws:SecureTransport" = "true"
            }
          }
          "Effect" = "Allow"
          "Resource" = concat([
            local.dev_data_outputs.TokenHashSecretArn,
            local.dev_data_outputs.AdminApiTokenSecretArn,
            aws_secretsmanager_secret.metadata["mail_encryption"].arn,
            aws_secretsmanager_secret.metadata["management_response"].arn,
            local.dev_data_outputs.RdsSecretArn,
            aws_secretsmanager_secret.metadata["telemetry_jwt_private"].arn,
            aws_secretsmanager_secret.metadata["telemetry_jwt_public"].arn,
            aws_secretsmanager_secret.metadata["user_jwt_private"].arn,
            aws_secretsmanager_secret.metadata["user_jwt_public"].arn,
          ], [for secret in aws_secretsmanager_secret.oidc : secret.arn])
        },
        {
          "Action" = "ses:SendEmail"
          "Condition" = {
            "StringEquals" = {
              "ses:FromAddress" = "no-reply@pulsemetry.co.kr"
            }
          }
          "Effect"   = "Allow"
          "Resource" = "arn:aws:ses:${local.dev_region}:${local.dev_account_id}:identity/*"
        },
      ]
      "Version" = "2012-10-17"
    }
    "telemetry-ingest" = {
      "Statement" = [
        {
          "Action" = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue"]
          "Condition" = {
            "Bool" = {
              "aws:SecureTransport" = "true"
            }
          }
          "Effect" = "Allow"
          "Resource" = [
            local.dev_data_outputs.TokenHashSecretArn,
            local.dev_data_outputs.RdsSecretArn,
            aws_secretsmanager_secret.metadata["telemetry_jwt_public"].arn,
          ]
        },
        {
          "Action" = "s3:PutObject"
          "Condition" = {
            "Bool" = {
              "aws:SecureTransport" = "true"
            }
          }
          "Effect"   = "Allow"
          "Resource" = "${aws_s3_bucket.archive.arn}/eks/*"
        },
      ]
      "Version" = "2012-10-17"
    }
    "dashboard" = {
      "Statement" = [
        {
          "Action" = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue"]
          "Condition" = {
            "Bool" = {
              "aws:SecureTransport" = "true"
            }
          }
          "Effect" = "Allow"
          "Resource" = [
            local.dev_data_outputs.DashboardClickHouseCacheSecretArn,
            local.dev_data_outputs.DashboardClickHouseSourceSecretArn,
            local.dev_data_outputs.DashboardRdsCacheSecretArn,
            local.dev_data_outputs.DashboardRdsSourceSecretArn,
            aws_secretsmanager_secret.metadata["user_jwt_public"].arn,
          ]
        },
      ]
      "Version" = "2012-10-17"
    }
    "telemetry-gateway" = {
      "Statement" = [
        {
          "Action" = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue"]
          "Condition" = {
            "Bool" = {
              "aws:SecureTransport" = "true"
            }
          }
          "Effect"   = "Allow"
          "Resource" = aws_secretsmanager_secret.metadata["telemetry_jwt_public"].arn
        },
      ]
      "Version" = "2012-10-17"
    }
    "fluent-bit" = {
      "Statement" = [
        {
          "Action" = [
            "logs:CreateLogStream",
            "logs:DescribeLogStreams",
            "logs:PutLogEvents",
          ]
          "Effect" = "Allow"
          "Resource" = [
            "${aws_cloudwatch_log_group.dev["observability"].arn}:*",
            "${aws_cloudwatch_log_group.dev["application"].arn}:*",
          ]
        },
      ]
      "Version" = "2012-10-17"
    }
    "grafana" = {
      "Statement" = [
        {
          "Action"   = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue"]
          "Effect"   = "Allow"
          "Resource" = local.dev_data_outputs.GrafanaAdminSecretArn
        },
        {
          "Action" = [
            "cloudwatch:GetMetricData",
            "cloudwatch:ListMetrics",
            "logs:DescribeLogGroups",
            "logs:GetQueryResults",
            "logs:StopQuery",
          ]
          "Condition" = {
            "StringEquals" = {
              "aws:RequestedRegion" = "${local.dev_region}"
            }
          }
          "Effect"   = "Allow"
          "Resource" = "*"
        },
        {
          "Action" = [
            "logs:DescribeLogStreams",
            "logs:GetLogEvents",
            "logs:GetLogGroupFields",
            "logs:StartQuery",
          ]
          "Effect" = "Allow"
          "Resource" = [
            "${aws_cloudwatch_log_group.dev["events"].arn}:*",
            "${aws_cloudwatch_log_group.dev["observability"].arn}:*",
            "${aws_cloudwatch_log_group.dev["application"].arn}:*",
            "arn:aws:logs:${local.dev_region}:${local.dev_account_id}:log-group:/aws/eks/${local.dev_cluster}/cluster:*",
          ]
        },
      ]
      "Version" = "2012-10-17"
    }
    "events" = {
      "Statement" = [
        {
          "Action" = [
            "logs:CreateLogStream",
            "logs:DescribeLogStreams",
            "logs:PutLogEvents",
          ]
          "Effect"   = "Allow"
          "Resource" = "${aws_cloudwatch_log_group.dev["events"].arn}:*"
        },
      ]
      "Version" = "2012-10-17"
    }
  }
}
