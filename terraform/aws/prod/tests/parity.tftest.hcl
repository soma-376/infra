mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "000000000000" }
  }

  mock_resource "aws_lb" {
    defaults = {
      arn      = "arn:aws:elasticloadbalancing:ap-northeast-2:000000000000:loadbalancer/app/soma-376-prod/0000000000000000"
      dns_name = "prod.example.test"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::000000000000:role/mock-prod-task" }
  }

  mock_resource "aws_iam_instance_profile" {
    defaults = { arn = "arn:aws:iam::000000000000:instance-profile/mock-prod-clickhouse" }
  }

  mock_resource "aws_lb_listener" {
    defaults = { arn = "arn:aws:elasticloadbalancing:ap-northeast-2:000000000000:listener/app/mock-prod/0000000000000000/0000000000000001" }
  }

  mock_resource "aws_lb_target_group" {
    defaults = { arn = "arn:aws:elasticloadbalancing:ap-northeast-2:000000000000:targetgroup/mock-prod/0000000000000000" }
  }

  mock_resource "aws_ecs_cluster" {
    defaults = { arn = "arn:aws:ecs:ap-northeast-2:000000000000:cluster/soma-376-prod" }
  }

  mock_resource "aws_ecs_task_definition" {
    defaults = { arn = "arn:aws:ecs:ap-northeast-2:000000000000:task-definition/mock-prod:1" }
  }

  mock_resource "aws_launch_template" {
    defaults = { id = "lt-00000000000000000", latest_version = 1 }
  }

  mock_resource "aws_autoscaling_group" {
    defaults = { arn = "arn:aws:autoscaling:ap-northeast-2:000000000000:autoScalingGroup:00000000-0000-4000-8000-000000000000:autoScalingGroupName/mock-prod" }
  }

  mock_resource "aws_service_discovery_service" {
    defaults = { arn = "arn:aws:servicediscovery:ap-northeast-2:000000000000:service/srv-fixture" }
  }

  mock_resource "aws_cognito_user_pool" {
    defaults = {
      id  = "ap-northeast-2_Fixture"
      arn = "arn:aws:cognito-idp:ap-northeast-2:000000000000:userpool/ap-northeast-2_Fixture"
    }
  }
}

mock_provider "aws" {
  alias = "s3"
}

override_resource {
  target = aws_cloudformation_stack.aurora_credentials
  values = {
    outputs = {
      ClusterIdentifier   = "prod-aurora-fixture"
      MasterSecretArn     = "arn:aws:secretsmanager:ap-northeast-2:000000000000:secret:mock-aurora-master-abcdef"
      DerivedDsnSecretArn = "arn:aws:secretsmanager:ap-northeast-2:000000000000:secret:mock-aurora-dsn-abcdef"
    }
  }
}

override_resource {
  target = aws_cloudformation_stack.cognito_client
  values = { outputs = { ClientId = "clientfixture" } }
}

run "http_and_runtime_contracts" {
  command = apply

  assert {
    condition = (
      length(aws_lb_listener.https) == 0 &&
      one(aws_lb_listener.http.default_action).type == "fixed-response" &&
      one(one(aws_lb_listener.http.default_action).fixed_response).status_code == "404" &&
      alltrue([for rule in aws_lb_listener_rule.prod : [for action in rule.action : action.type] == ["forward"]])
    )
    error_message = "HTTP 모드는 404 기본 응답과 인증 동작 없는 두 경로를 사용해야 한다."
  }

  assert {
    condition = (
      aws_subnet.prod["db-1"].cidr_block == "10.0.4.0/24" &&
      length(aws_route.app) == 2 &&
      length(aws_vpc_endpoint.s3.route_table_ids) == 6 &&
      length(aws_vpc_security_group_ingress_rule.prod) == 8 &&
      length(aws_default_security_group.prod.ingress) == 0 &&
      length(aws_default_security_group.prod.egress) == 0
    )
    error_message = "두 AZ의 계층, S3 경로, SG 경계를 보존해야 한다."
  }

  assert {
    condition = (
      one(aws_ecs_task_definition.prod["collector"].runtime_platform).cpu_architecture == "ARM64" &&
      one([for container in jsondecode(aws_ecs_task_definition.prod["collector"].container_definitions) : container.user if container.name == "otel-collector"]) == "0" &&
      !one([for container in jsondecode(aws_ecs_task_definition.prod["dashboard"].container_definitions) : container.essential if container.name == "batch-processor"]) &&
      aws_ecs_service.clickhouse.deployment_minimum_healthy_percent == 0 &&
      aws_ecs_service.clickhouse.deployment_maximum_percent == 100 &&
      one(aws_ecs_capacity_provider.clickhouse.auto_scaling_group_provider).managed_termination_protection == "DISABLED"
    )
    error_message = "Fargate 실행과 단일 호스트 ClickHouse 교체 정책을 보존해야 한다."
  }

  assert {
    condition = (
      one([for container in jsondecode(aws_ecs_task_definition.prod["collector"].container_definitions) : one(container.secrets).name if container.name == "post-processor"]) == "ENRICHMENT_PG_DSN" &&
      one([for container in jsondecode(aws_ecs_task_definition.prod["dashboard"].container_definitions) : one(container.secrets).name if container.name == "api-server"]) == "DB_CREDS" &&
      jsondecode(aws_cloudformation_stack.aurora_credentials.template_body).Resources.DerivedDsn.Properties.SecretString["Fn::Join"][1][2] == " port=5432 dbname=controlplane user={{resolve:secretsmanager:" &&
      jsondecode(aws_cloudformation_stack.cognito_client.template_body).Resources.Client.Properties.CallbackURLs == ["https://prod.example.test/oauth2/idpresponse"] &&
      output.user_pool_client_id == "clientfixture"
    )
    error_message = "Secret 값은 AWS에서 생성하고 컨테이너에는 기존 계약의 ARN만 전달해야 한다."
  }
}

run "https_listener_contracts" {
  command = apply

  variables {
    certificate_arn = "arn:aws:acm:ap-northeast-2:000000000000:certificate/00000000-0000-4000-8000-000000000000"
    domain_name     = "prod.example.test"
  }

  assert {
    condition = (
      one(one(aws_lb_listener.http.default_action).redirect).status_code == "HTTP_301" &&
      one(aws_lb_listener.https).port == 443 &&
      one(aws_lb_listener.https).ssl_policy == "ELBSecurityPolicy-TLS13-1-2-PQ-2025-09" &&
      [for action in aws_lb_listener_rule.prod["collector"].action : action.type] == ["jwt-validation", "forward"] &&
      [for action in aws_lb_listener_rule.prod["dashboard"].action : action.type] == ["authenticate-cognito", "forward"] &&
      one(aws_lb_listener_rule.prod["collector"].action[0].jwt_validation).jwks_endpoint == "https://cognito-idp.ap-northeast-2.amazonaws.com/ap-northeast-2_Fixture/.well-known/jwks.json" &&
      one(aws_lb_listener_rule.prod["dashboard"].action[0].authenticate_cognito).user_pool_client_id == "clientfixture"
    )
    error_message = "HTTPS 모드의 HTTP 리디렉션과 경로별 인증 순서를 보존해야 한다."
  }
}
