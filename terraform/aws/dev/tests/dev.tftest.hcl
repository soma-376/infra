mock_provider "aws" {}

mock_provider "aws" {
  alias = "s3"
}

run "official_dev_profile" {
  command = plan

  assert {
    condition = (
      aws_eks_cluster.dev.vpc_config[0].endpoint_private_access &&
      !aws_eks_cluster.dev.vpc_config[0].endpoint_public_access &&
      aws_eks_cluster.dev.compute_config[0].enabled &&
      length(aws_eks_cluster.dev.compute_config[0].node_pools) == 0 &&
      length(aws_eks_access_entry.dev) == 4 &&
      length(aws_eks_pod_identity_association.dev) == 8
    )
    error_message = "dev의 private Auto Mode와 AccessEntry·Pod Identity 구성이 달라졌습니다."
  }

  assert {
    condition = (
      length(aws_security_group.dev) == 9 &&
      length(aws_vpc_security_group_ingress_rule.dev) == 52 &&
      length(aws_vpc_security_group_egress_rule.dev) == 11 &&
      aws_vpc_security_group_ingress_rule.dev["observability-apps-tcp-9090"].from_port == 9090 &&
      aws_vpc_security_group_ingress_rule.dev["rds-db-relay-tcp-5432"].from_port == 5432
    )
    error_message = "현행 dev SG 규칙과 일치하지 않습니다."
  }

  assert {
    condition = (
      length(aws_lb_listener_rule.dev) == 53 &&
      length(aws_lb_target_group.dev) == 4 &&
      aws_lb_target_group.dev["gateway"].port == 30082 &&
      local.dev_alb_rules[0].target == "gateway" &&
      aws_lb_listener.https.default_action[0].fixed_response[0].status_code == "404" &&
      aws_lb_listener.https.ssl_policy == "ELBSecurityPolicy-TLS13-1-2-Res-2021-06" &&
      length(aws_lb_listener_certificate.additional) == 1
    )
    error_message = "dev ALB 라우팅, HTTPS 정책 또는 인증서 구성이 달라졌습니다."
  }

  assert {
    condition = (
      length(jsondecode(aws_wafv2_web_acl.dev.rule_json)) == 12 &&
      !aws_wafv2_web_acl.dev.visibility_config[0].sampled_requests_enabled &&
      aws_cloudwatch_log_group.waf.retention_in_days == 14 &&
      aws_wafv2_web_acl_logging_configuration.dev.logging_filter[0].default_behavior == "DROP"
    )
    error_message = "dev WAF 규칙, 데이터 보호 또는 로그 수명이 달라졌습니다."
  }

  assert {
    condition = (
      length(aws_cloudwatch_metric_alarm.dev_telemetry) == 9 &&
      length(aws_cloudwatch_log_metric_filter.dev_telemetry) == 9 &&
      aws_cloudwatch_metric_alarm.dev_telemetry["TelemetryGatewayRejected"].threshold == 50 &&
      aws_s3_bucket_lifecycle_configuration.dev["archive"].rule[0].expiration[0].days == 7 &&
      aws_s3_bucket_lifecycle_configuration.dev["diagnostics"].rule[0].expiration[0].days == 14
    )
    error_message = "dev 경보 또는 S3 보존 설정이 달라졌습니다."
  }

  assert {
    condition = (
      output.dev_outputs.DevEksStack.KafkaProvider == "strimzi" &&
      output.dev_outputs.DevEksStack.KafkaStage == "main" &&
      output.dev_outputs.DevEksStack.ArchivePrefix == "eks" &&
      output.dev_outputs.DevEdgeStack.ValidationOtlpTarget == "gateway" &&
      length(keys(output.dev_outputs.DevEksStack)) == 53 &&
      length(keys(output.dev_outputs.DevDataStack)) == 10 &&
      length(keys(output.dev_outputs.DevEdgeStack)) == 11
    )
    error_message = "기존 dev 배포 출력의 키 또는 main 경로가 달라졌습니다."
  }
}
