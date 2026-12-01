data "aws_caller_identity" "prod" {}

locals {
  ecr_repositories = {
    collector  = ["post-processor"]
    dashboard  = ["api-server", "batch-processor"]
    clickhouse = []
  }
  ecr_prefix      = "${data.aws_caller_identity.prod.account_id}.dkr.ecr.${var.region}.amazonaws.com/soma-376"
  clickhouse_host = "clickhouse.obs.local"
  names = {
    collector       = "/ecs/collector"
    post-processor  = "/ecs/post-processor"
    api-server      = "/ecs/api-server"
    batch-processor = "/ecs/batch"
    clickhouse      = "/ecs/clickhouse"
  }
  awslogs = {
    for name, group in aws_cloudwatch_log_group.ecs : name => {
      logDriver = "awslogs"
      options = {
        awslogs-group         = group.name
        awslogs-region        = var.region
        awslogs-stream-prefix = name == "collector" ? "otel-collector" : name
      }
    }
  }
  aurora_credentials = aws_cloudformation_stack.aurora_credentials.outputs
  containers = {
    collector = [
      {
        name             = "otel-collector"
        image            = "otel/opentelemetry-collector-contrib"
        essential        = true
        user             = "0"
        command          = ["--config=env:OTEL_CONFIG"]
        environment      = [{ name = "OTEL_CONFIG", value = file("${path.module}/../../../config/otel-collector.yaml") }]
        portMappings     = [{ containerPort = 4318, protocol = "tcp" }]
        logConfiguration = local.awslogs["collector"]
      },
      {
        name      = "post-processor"
        image     = "${local.ecr_prefix}/post-processor:prod"
        essential = true
        environment = [
          { name = "ENRICHMENT_CH_URL", value = "http://${local.clickhouse_host}:8123" },
          { name = "ENRICHMENT_CH_DB", value = "default" },
          { name = "RAW_BUCKET", value = aws_s3_bucket.private["raw-signals"].bucket },
        ]
        secrets          = [{ name = "ENRICHMENT_PG_DSN", valueFrom = local.aurora_credentials.DerivedDsnSecretArn }]
        portMappings     = [{ containerPort = 8080, protocol = "tcp" }]
        logConfiguration = local.awslogs["post-processor"]
      },
    ]
    dashboard = [
      {
        name             = "api-server"
        image            = "${local.ecr_prefix}/api-server:prod"
        essential        = true
        environment      = [{ name = "DB_NAME", value = "controlplane" }]
        secrets          = [{ name = "DB_CREDS", valueFrom = local.aurora_credentials.MasterSecretArn }]
        portMappings     = [{ containerPort = 8080, protocol = "tcp" }]
        logConfiguration = local.awslogs["api-server"]
      },
      {
        name             = "batch-processor"
        image            = "${local.ecr_prefix}/batch-processor:prod"
        essential        = false
        environment      = [{ name = "CLICKHOUSE_HOST", value = local.clickhouse_host }]
        logConfiguration = local.awslogs["batch-processor"]
      },
    ]
    clickhouse = [
      {
        name              = "clickhouse"
        image             = "clickhouse/clickhouse-server:24.8-alpine"
        essential         = true
        memoryReservation = 1024
        environment = [
          { name = "CLICKHOUSE_DB", value = "default" },
          { name = "CLICKHOUSE_USER", value = "default" },
          { name = "CLICKHOUSE_PASSWORD", value = "" },
          { name = "CLICKHOUSE_DEFAULT_ACCESS_MANAGEMENT", value = "1" },
          { name = "AWS_REGION", value = var.region },
        ]
        portMappings = [
          { containerPort = 8123, protocol = "tcp" },
          { containerPort = 9000, protocol = "tcp" },
        ]
        mountPoints      = [{ sourceVolume = "ch-data", containerPath = "/var/lib/clickhouse", readOnly = false }]
        logConfiguration = local.awslogs["clickhouse"]
      },
    ]
  }
  tasks = {
    collector  = { fargate = true, family = "ApplicationStackCollectorTaskD6F1378E", memory = 1024, logs = ["collector", "post-processor"] }
    dashboard  = { fargate = true, family = "ApplicationStackDashboardTaskB506D2CB", memory = 2048, logs = ["api-server", "batch-processor"] }
    clickhouse = { fargate = false, family = "ApplicationStackClickhouseTask312A9D97", memory = null, logs = ["clickhouse"] }
  }
}

resource "aws_cloudwatch_log_group" "ecs" {
  for_each          = local.names
  name              = each.value
  retention_in_days = 14
  tags              = local.tags
}

resource "aws_ecs_cluster" "prod" {
  name = "soma-376-prod"
  tags = local.tags
}

locals {
  ecs_task_trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  exec_statement = {
    Effect = "Allow"
    Action = [
      "ssmmessages:CreateControlChannel", "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel", "ssmmessages:OpenDataChannel",
    ]
    Resource = "*"
  }
  ecr_pull_statements = {
    for key, repositories in local.ecr_repositories : key => length(repositories) == 0 ? [] : [
      {
        Effect   = "Allow"
        Action   = ["ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
        Resource = [for repo in repositories : "arn:aws:ecr:${var.region}:${data.aws_caller_identity.prod.account_id}:repository/soma-376/${repo}"]
      },
      {
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = ["*"]
      },
    ]
  }
  task_secret_arns = {
    collector = local.aurora_credentials.DerivedDsnSecretArn
    dashboard = local.aurora_credentials.MasterSecretArn
  }
}

resource "aws_iam_role" "task" {
  for_each           = local.tasks
  name               = "soma-376-prod-${each.key}-task"
  assume_role_policy = local.ecs_task_trust
  tags               = local.tags
}

resource "aws_iam_role" "execution" {
  for_each           = local.tasks
  name               = "soma-376-prod-${each.key}-execution"
  assume_role_policy = local.ecs_task_trust
  tags               = local.tags
}

resource "aws_iam_role_policy" "ecs_exec" {
  for_each = toset(["collector", "dashboard"])
  name     = "ecs-exec"
  role     = aws_iam_role.task[each.key].name
  policy   = jsonencode({ Version = "2012-10-17", Statement = [local.exec_statement] })
}

resource "aws_iam_role_policy" "raw_signals" {
  name = "raw-signals"
  role = aws_iam_role.task["collector"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "s3:Abort*", "s3:DeleteObject*", "s3:GetBucket*", "s3:GetObject*", "s3:List*",
        "s3:PutObject", "s3:PutObjectLegalHold", "s3:PutObjectRetention",
        "s3:PutObjectTagging", "s3:PutObjectVersionTagging",
      ]
      Resource = [
        aws_s3_bucket.private["raw-signals"].arn,
        "${aws_s3_bucket.private["raw-signals"].arn}/*",
      ]
    }]
  })
}

resource "aws_iam_role_policy" "execution" {
  for_each = local.tasks
  name     = "task-execution"
  role     = aws_iam_role.execution[each.key].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [{
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = [for name in each.value.logs : "${aws_cloudwatch_log_group.ecs[name].arn}:*"]
      }],
      local.ecr_pull_statements[each.key],
      contains(keys(local.task_secret_arns), each.key) ? [{
        Effect   = "Allow"
        Action   = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue"]
        Resource = [local.task_secret_arns[each.key]]
      }] : [],
    )
  })
}

resource "aws_ecs_task_definition" "prod" {
  for_each                 = local.tasks
  family                   = each.value.family
  container_definitions    = jsonencode(local.containers[each.key])
  requires_compatibilities = [each.value.fargate ? "FARGATE" : "EC2"]
  network_mode             = "awsvpc"
  cpu                      = each.value.fargate ? "512" : null
  memory                   = each.value.fargate ? tostring(each.value.memory) : null
  execution_role_arn       = aws_iam_role.execution[each.key].arn
  task_role_arn            = aws_iam_role.task[each.key].arn
  dynamic "runtime_platform" {
    for_each = each.value.fargate ? [1] : []
    content {
      cpu_architecture        = "ARM64"
      operating_system_family = "LINUX"
    }
  }
  dynamic "volume" {
    for_each = each.value.fargate ? [] : [1]
    content {
      name      = "ch-data"
      host_path = "/data/clickhouse"
    }
  }
  tags = local.tags
}

resource "aws_ecs_service" "fargate" {
  for_each                           = { collector = "otel-collector", dashboard = "api-server" }
  name                               = each.key
  cluster                            = aws_ecs_cluster.prod.arn
  task_definition                    = aws_ecs_task_definition.prod[each.key].arn
  launch_type                        = "FARGATE"
  desired_count                      = 1
  deployment_minimum_healthy_percent = 50
  deployment_maximum_percent         = 200
  enable_execute_command             = true
  health_check_grace_period_seconds  = 60
  propagate_tags                     = "SERVICE"
  network_configuration {
    assign_public_ip = false
    subnets          = [aws_subnet.prod["app-1"].id]
    security_groups  = [aws_security_group.prod[each.key].id]
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.prod[each.key].arn
    container_name   = each.value
    container_port   = local.alb_routes[each.key].port
  }
  tags = local.tags
  depends_on = [
    aws_lb_listener_rule.prod, aws_iam_role_policy.execution, aws_iam_role_policy.ecs_exec,
    aws_iam_role_policy.raw_signals, aws_rds_cluster_instance.writer,
    aws_route.app, aws_route_table_association.prod,
    aws_vpc_security_group_ingress_rule.prod, aws_vpc_security_group_egress_rule.prod,
  ]
}

resource "aws_service_discovery_private_dns_namespace" "prod" {
  name = "obs.local"
  vpc  = aws_vpc.prod.id
  tags = local.tags
}

resource "aws_service_discovery_service" "clickhouse" {
  name = "clickhouse"
  dns_config {
    namespace_id   = aws_service_discovery_private_dns_namespace.prod.id
    routing_policy = "MULTIVALUE"
    dns_records {
      ttl  = 60
      type = "A"
    }
  }
  health_check_custom_config {}
  tags = local.tags
}

resource "aws_ecs_service" "clickhouse" {
  name                               = "clickhouse"
  cluster                            = aws_ecs_cluster.prod.arn
  task_definition                    = aws_ecs_task_definition.prod["clickhouse"].arn
  desired_count                      = 1
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100
  propagate_tags                     = "SERVICE"
  capacity_provider_strategy {
    capacity_provider = aws_ecs_capacity_provider.clickhouse.name
    weight            = 1
  }
  network_configuration {
    assign_public_ip = false
    subnets          = [aws_subnet.prod["app-1"].id]
    security_groups  = [aws_security_group.prod["clickhouse"].id]
  }
  service_registries {
    registry_arn = aws_service_discovery_service.clickhouse.arn
  }
  tags       = local.tags
  depends_on = [aws_ecs_cluster_capacity_providers.prod, aws_iam_role_policy.execution]
}
