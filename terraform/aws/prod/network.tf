variable "availability_zones" {
  description = "CDK 합성 기준의 주 AZ와 보조 AZ를 순서대로 지정한다."
  type        = list(string)
  default     = ["ap-northeast-2a", "ap-northeast-2b"]
  validation {
    condition     = length(var.availability_zones) == 2 && length(distinct(var.availability_zones)) == 2
    error_message = "서로 다른 AZ 두 개가 필요하다."
  }
}

locals {
  tags = { Org = "soma-376", Env = "mvp", ManagedBy = "cdk" }
  subnet_cidr_indices = {
    public-1 = 0
    public-2 = 1
    app-1    = 2
    app-2    = 3
    db-1     = 4
    db-2     = 5
  }
  subnet_types = { public = "Public", app = "Private", db = "Isolated" }
  subnet_names = {
    for key in keys(local.subnet_cidr_indices) :
    key => "NetworkStack/Vpc/${split("-", key)[0]}Subnet${split("-", key)[1]}"
  }
  security_groups = {
    alb             = "ALB - inbound 80/443 from anywhere"
    collector       = "Collector Fargate service"
    dashboard       = "Dashboard Fargate service"
    clickhouse      = "ClickHouse EC2 task"
    aurora          = "Aurora control plane"
    clickhouse_host = "ClickHouse EC2 host"
  }
  ingress_from_group = {
    collector_otlp         = { target = "collector", source = "alb", port = 4318 }
    dashboard_api          = { target = "dashboard", source = "alb", port = 8080 }
    clickhouse_http_otlp   = { target = "clickhouse", source = "collector", port = 8123 }
    clickhouse_native_otlp = { target = "clickhouse", source = "collector", port = 9000 }
    clickhouse_http_api    = { target = "clickhouse", source = "dashboard", port = 8123 }
    clickhouse_native_api  = { target = "clickhouse", source = "dashboard", port = 9000 }
    aurora_collector       = { target = "aurora", source = "collector", port = 5432 }
    aurora_dashboard       = { target = "aurora", source = "dashboard", port = 5432 }
  }
}

resource "aws_vpc" "prod" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = merge(local.tags, { Name = "NetworkStack/Vpc" })
}

resource "aws_default_security_group" "prod" {
  vpc_id = aws_vpc.prod.id
  tags   = local.tags
}

resource "aws_subnet" "prod" {
  for_each                = local.subnet_cidr_indices
  vpc_id                  = aws_vpc.prod.id
  availability_zone       = var.availability_zones[each.value % 2]
  cidr_block              = cidrsubnet(aws_vpc.prod.cidr_block, 8, each.value)
  map_public_ip_on_launch = startswith(each.key, "public-")
  tags = merge(local.tags, {
    Name                  = local.subnet_names[each.key]
    "aws-cdk:subnet-name" = split("-", each.key)[0]
    "aws-cdk:subnet-type" = local.subnet_types[split("-", each.key)[0]]
  })
}

resource "aws_internet_gateway" "prod" {
  vpc_id = aws_vpc.prod.id
  tags   = merge(local.tags, { Name = "NetworkStack/Vpc" })
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = merge(local.tags, { Name = local.subnet_names["public-1"] })
}

resource "aws_nat_gateway" "prod" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.prod["public-1"].id
  tags          = merge(local.tags, { Name = local.subnet_names["public-1"] })
  depends_on    = [aws_internet_gateway.prod]
}

resource "aws_route_table" "prod" {
  for_each = local.subnet_cidr_indices
  vpc_id   = aws_vpc.prod.id
  tags     = merge(local.tags, { Name = local.subnet_names[each.key] })
}

resource "aws_route_table_association" "prod" {
  for_each       = aws_route_table.prod
  route_table_id = each.value.id
  subnet_id      = aws_subnet.prod[each.key].id
}

resource "aws_route" "public" {
  for_each               = toset(["public-1", "public-2"])
  route_table_id         = aws_route_table.prod[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.prod.id
}

resource "aws_route" "app" {
  for_each               = toset(["app-1", "app-2"])
  route_table_id         = aws_route_table.prod[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.prod.id
}

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.prod.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [for table in aws_route_table.prod : table.id]
  tags              = local.tags
}

resource "aws_security_group" "prod" {
  for_each    = local.security_groups
  vpc_id      = aws_vpc.prod.id
  description = each.value
  tags        = local.tags
}

resource "aws_vpc_security_group_egress_rule" "prod" {
  for_each          = aws_security_group.prod
  security_group_id = each.value.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "alb" {
  for_each          = toset(["80", "443"])
  security_group_id = aws_security_group.prod["alb"].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.key)
  to_port           = tonumber(each.key)
}

resource "aws_vpc_security_group_ingress_rule" "prod" {
  for_each                     = local.ingress_from_group
  security_group_id            = aws_security_group.prod[each.value.target].id
  referenced_security_group_id = aws_security_group.prod[each.value.source].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}
