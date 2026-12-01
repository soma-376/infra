variable "clickhouse_ami_id" {
  description = "ClickHouse EC2가 사용할 ARM64 ECS 최적화 AMI 또는 EC2의 SSM 참조다."
  type        = string
  default     = "resolve:ssm:/aws/service/ecs/optimized-ami/amazon-linux-2023/arm64/recommended/image_id"
}

resource "aws_iam_role" "clickhouse_host" {
  name = "soma-376-prod-clickhouse-host"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "clickhouse_ssm" {
  role       = aws_iam_role.clickhouse_host.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "clickhouse_ecs" {
  name = "ecs-agent"
  role = aws_iam_role.clickhouse_host.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ecs:DeregisterContainerInstance", "ecs:RegisterContainerInstance", "ecs:Submit*"]
        Resource = aws_ecs_cluster.prod.arn
      },
      {
        Effect    = "Allow"
        Action    = ["ecs:Poll", "ecs:StartTelemetrySession"]
        Resource  = "*"
        Condition = { ArnEquals = { "ecs:cluster" = aws_ecs_cluster.prod.arn } }
      },
      {
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken", "ecs:DiscoverPollEndpoint", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "*"
      },
    ]
  })
}

resource "aws_iam_instance_profile" "clickhouse" {
  name = aws_iam_role.clickhouse_host.name
  role = aws_iam_role.clickhouse_host.name
  tags = local.tags
}

resource "aws_launch_template" "clickhouse" {
  name                   = "soma-376-prod-clickhouse"
  image_id               = var.clickhouse_ami_id
  instance_type          = "t4g.small"
  vpc_security_group_ids = [aws_security_group.prod["clickhouse_host"].id]
  user_data              = base64encode(templatefile("${path.module}/clickhouse-user-data.sh.tftpl", { cluster = aws_ecs_cluster.prod.name }))
  iam_instance_profile {
    arn = aws_iam_instance_profile.clickhouse.arn
  }
  metadata_options {
    http_tokens = "required"
  }
  dynamic "block_device_mappings" {
    for_each = { "/dev/xvda" = 30, "/dev/xvdb" = 50 }
    content {
      device_name = block_device_mappings.key
      ebs {
        volume_size = block_device_mappings.value
        volume_type = "gp3"
      }
    }
  }
  dynamic "tag_specifications" {
    for_each = toset(["instance", "volume"])
    content {
      resource_type = tag_specifications.key
      tags          = merge(local.tags, { Name = "ApplicationStack/ClickhouseAsg/LaunchTemplate" })
    }
  }
  tags = local.tags
}

resource "aws_autoscaling_group" "clickhouse" {
  name                = "soma-376-prod-clickhouse"
  min_size            = 1
  max_size            = 1
  desired_capacity    = 1
  vpc_zone_identifier = [aws_subnet.prod["app-1"].id]
  launch_template {
    id      = aws_launch_template.clickhouse.id
    version = aws_launch_template.clickhouse.latest_version
  }
  dynamic "tag" {
    for_each = merge(local.tags, { Name = "ApplicationStack/ClickhouseAsg", AmazonECSManaged = "" })
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }
  depends_on = [
    aws_iam_role_policy_attachment.clickhouse_ssm, aws_iam_role_policy.clickhouse_ecs,
    aws_route.app, aws_route_table_association.prod, aws_vpc_security_group_egress_rule.prod,
  ]
}

resource "aws_ecs_capacity_provider" "clickhouse" {
  name = "soma-376-prod-clickhouse"
  auto_scaling_group_provider {
    auto_scaling_group_arn         = aws_autoscaling_group.clickhouse.arn
    managed_draining               = "ENABLED"
    managed_termination_protection = "DISABLED"
    managed_scaling {
      status          = "ENABLED"
      target_capacity = 100
    }
  }
  tags = local.tags
}

resource "aws_ecs_cluster_capacity_providers" "prod" {
  cluster_name       = aws_ecs_cluster.prod.name
  capacity_providers = [aws_ecs_capacity_provider.clickhouse.name]
}
