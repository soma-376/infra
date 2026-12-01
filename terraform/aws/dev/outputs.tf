output "dev_outputs" {
  description = "기존 values 생성기와 수동 운영 도구가 읽는 dev 배포 메타데이터"
  value = {
    DevNetworkStack = {}
    DevDataStack = {
      DbRelayInstanceId                    = aws_instance.relay["db"].id
      DbOperatorRoleArn                    = aws_iam_role.dev["db-operator"].arn
      DbRelayPostgresSessionDocumentName   = aws_ssm_document.relay["postgres"].name
      DbRelayClickHouseSessionDocumentName = aws_ssm_document.relay["clickhouse"].name
      ManagementResponseKeySecretArn       = aws_secretsmanager_secret.metadata["management_response"].arn
      MailEncryptionKeySecretArn           = aws_secretsmanager_secret.metadata["mail_encryption"].arn
      MailDkimRecords = jsonencode([
        for token in coalesce(try(aws_sesv2_email_identity.dev.dkim_signing_attributes[0].tokens, null), []) : {
          name  = "${token}._domainkey.${aws_sesv2_email_identity.dev.email_identity}"
          value = "${token}.dkim.amazonses.com"
        }
      ])
      TelemetryJwtPrivateKeySecretArn = aws_secretsmanager_secret.metadata["telemetry_jwt_private"].arn
      TelemetryJwtPublicKeysSecretArn = aws_secretsmanager_secret.metadata["telemetry_jwt_public"].arn
      OidcClientSecretArns            = jsonencode({ for key, secret in aws_secretsmanager_secret.oidc : key => secret.arn })
    }
    DevEdgeStack = {
      ValidationAlbArn                         = aws_lb.dev.arn
      ValidationPublicBaseUrl                  = local.dev_profile.publicBaseUrl
      ValidationTelemetryIngestTargetGroupArn  = aws_lb_target_group.dev["ingest"].arn
      ValidationEnrollmentApiTargetGroupArn    = aws_lb_target_group.dev["enrollment"].arn
      ValidationDashboardApiTargetGroupArn     = aws_lb_target_group.dev["dashboard"].arn
      ValidationTelemetryGatewayTargetGroupArn = aws_lb_target_group.dev["gateway"].arn
      ValidationOtlpTarget                     = local.dev_profile.context.devEksOtlpTarget
      RdsEndpoint                              = local.dev_data_outputs.RdsEndpoint
      RdsSecretArn                             = local.dev_data_outputs.RdsSecretArn
      TokenHashSecretArn                       = local.dev_data_outputs.TokenHashSecretArn
      AdminApiTokenSecretArn                   = local.dev_data_outputs.AdminApiTokenSecretArn
    }
    DevEksStack = {
      EksLbcRoleArn                      = aws_iam_role.dev["eks-lbc"].arn
      RuntimeEnrollmentRoleArn           = aws_iam_role.dev["enrollment"].arn
      RuntimeTelemetryIngestRoleArn      = aws_iam_role.dev["telemetry-ingest"].arn
      RuntimeDashboardRoleArn            = aws_iam_role.dev["dashboard"].arn
      RuntimeFluentBitRoleArn            = aws_iam_role.dev["fluent-bit"].arn
      RuntimeTelemetryGatewayRoleArn     = aws_iam_role.dev["telemetry-gateway"].arn
      ApplicationLogGroupName            = aws_cloudwatch_log_group.dev["application"].name
      ArchivePrefix                      = local.dev_profile.context.devEksArchivePrefix
      ObservabilityNamespace             = local.dev_eks_pods.grafana.namespace
      GrafanaAdminSecretArn              = local.dev_data_outputs.GrafanaAdminSecretArn
      GrafanaRoleArn                     = aws_iam_role.dev["grafana"].arn
      KubernetesEventsRoleArn            = aws_iam_role.dev["events"].arn
      KubernetesEventsLogGroupName       = aws_cloudwatch_log_group.dev["events"].name
      ObservabilityLogGroupName          = aws_cloudwatch_log_group.dev["observability"].name
      DiagnosticsBucketName              = aws_s3_bucket.diagnostics.bucket
      EksControlPlaneLogGroupName        = "/aws/eks/${aws_eks_cluster.dev.name}/cluster"
      DbEndpoint                         = local.dev_data_outputs.RdsEndpoint
      DbSecretArn                        = local.dev_data_outputs.RdsSecretArn
      TokenHashSecretArn                 = local.dev_data_outputs.TokenHashSecretArn
      AdminApiTokenSecretArn             = local.dev_data_outputs.AdminApiTokenSecretArn
      DashboardRdsSourceSecretArn        = local.dev_data_outputs.DashboardRdsSourceSecretArn
      DashboardRdsCacheSecretArn         = local.dev_data_outputs.DashboardRdsCacheSecretArn
      DashboardClickHouseSourceSecretArn = local.dev_data_outputs.DashboardClickHouseSourceSecretArn
      DashboardClickHouseCacheSecretArn  = local.dev_data_outputs.DashboardClickHouseCacheSecretArn
      UserJwtPrivateKeySecretArn         = aws_secretsmanager_secret.metadata["user_jwt_private"].arn
      UserJwtPublicKeysSecretArn         = aws_secretsmanager_secret.metadata["user_jwt_public"].arn
      RawSignalBucketName                = aws_s3_bucket.archive.bucket
      EksClusterName                     = aws_eks_cluster.dev.name
      EksClusterEndpoint                 = aws_eks_cluster.dev.endpoint
      EksRegion                          = local.dev_region
      EksVpcId                           = aws_vpc.dev.id
      EksDashboardApiNodePort            = tostring(aws_lb_target_group.dev["dashboard"].port)
      EksTelemetryGatewayNodePort        = tostring(aws_lb_target_group.dev["gateway"].port)
      EksSubnetIds                       = join(",", [for subnet in aws_subnet.public : subnet.id])
      EksClickhouseAvailabilityZone      = aws_subnet.public["primary"].availability_zone
      EksAppNodeSecurityGroupId          = aws_security_group.dev["apps"].id
      ObservabilityNodeSecurityGroupId   = aws_security_group.dev["observability"].id
      EksClickhouseNodeSecurityGroupId   = aws_security_group.dev["clickhouse"].id
      EksControlPlaneSecurityGroupId     = aws_security_group.dev["control-plane"].id
      EksNodeRoleArn                     = aws_iam_role.dev["eks-node"].arn
      EksNodeRoleName                    = aws_iam_role.dev["eks-node"].name
      EksOperatorRoleArn                 = aws_iam_role.dev["eks-operator"].arn
      EksOperatorRoleName                = aws_iam_role.dev["eks-operator"].name
      EksValuesReaderRoleArn             = aws_iam_role.dev["eks-values-reader"].arn
      EksDeliveryObserverRoleArn         = aws_iam_role.dev["eks-delivery-observer"].arn
      EksRelayInstanceId                 = aws_instance.relay["eks"].id
      EksRelaySessionDocumentName        = aws_ssm_document.relay["eks"].name
      KafkaProvider                      = local.dev_profile.context.devKafkaProvider
      KafkaStage                         = "main"
      KafkaTopicName                     = "pulsemetry-dev-telemetry-ingress-main"
      KafkaConsumerGroupName             = "pulsemetry-dev-telemetry-ingest-main"
      EksKafkaNodeSecurityGroupId        = aws_security_group.dev["kafka"].id
      EksKafkaAvailabilityZone           = aws_subnet.public["primary"].availability_zone
    }
  }
}
