locals {
  dev_region     = var.region
  dev_account_id = "000000000000"
  dev_profile    = jsondecode(file("${path.module}/../../../config/dev/deployment.json"))
  dev_cluster    = "soma-376-dev-eks"
  dev_tags = {
    Env       = "dev"
    ManagedBy = "cdk"
    Org       = "soma-376"
  }
  dev_public_subnets = {
    primary   = { az = "${local.dev_region}a", cidr = "10.1.0.0/24", name = "DevNetworkStack/DevVpc/publicSubnet1" }
    secondary = { az = "${local.dev_region}b", cidr = "10.1.1.0/24", name = "DevNetworkStack/DevVpc/publicSubnet2" }
  }
  dev_security_groups = jsondecode(file("${path.module}/network-rules.json"))
  dev_ingress = {
    for rule in flatten([
      for rule in local.dev_security_groups.ingress : [
        for cidr in(rule.source == null ? split(",", local.dev_profile.context.devAllowedCidr) : [""]) :
        merge(rule, { cidr = cidr })
      ]
    ]) : "${rule.group}-${rule.source == null ? trimspace(rule.cidr) : rule.source}-${rule.protocol}-${coalesce(rule.port, 0)}" => rule
  }
  dev_egress = {
    for rule in local.dev_security_groups.egress :
    "${rule.group}-${coalesce(rule.destination, "internet")}-${rule.protocol}-${coalesce(rule.port, 0)}" => rule
  }
}

resource "aws_vpc" "dev" {
  cidr_block           = "10.1.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = merge(local.dev_tags, { Name = "DevNetworkStack/DevVpc" })

  lifecycle {
    precondition {
      condition = (
        local.dev_region == "ap-northeast-2" &&
        local.dev_profile.context.devKafkaProvider == "strimzi" &&
        local.dev_profile.context.devMskRetirementStage == "network-removed" &&
        local.dev_profile.context.devEksArchivePrefix == "eks" &&
        local.dev_profile.context.devEksOtlpTarget == "gateway"
      )
      error_message = "dev 구성은 서울 리전의 공식 Strimzi main profile을 사용합니다."
    }
  }
}

resource "aws_default_security_group" "dev" {
  vpc_id  = aws_vpc.dev.id
  ingress = []
  egress  = []
  tags    = local.dev_tags
}

resource "aws_internet_gateway" "dev" {
  vpc_id = aws_vpc.dev.id
  tags   = merge(local.dev_tags, { Name = "DevNetworkStack/DevVpc" })
}

resource "aws_subnet" "public" {
  for_each                = local.dev_public_subnets
  vpc_id                  = aws_vpc.dev.id
  availability_zone       = each.value.az
  cidr_block              = each.value.cidr
  map_public_ip_on_launch = true
  tags = merge(local.dev_tags, {
    Name                  = each.value.name
    "aws-cdk:subnet-name" = "public"
    "aws-cdk:subnet-type" = "Public"
  })
}

resource "aws_route_table" "public" {
  for_each = aws_subnet.public
  vpc_id   = aws_vpc.dev.id
  tags     = merge(local.dev_tags, { Name = local.dev_public_subnets[each.key].name })
}

resource "aws_route" "public" {
  for_each               = aws_route_table.public
  route_table_id         = each.value.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.dev.id
}

resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public[each.key].id
}

resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.dev.id
  vpc_endpoint_type = "Gateway"
  service_name      = "com.amazonaws.${local.dev_region}.s3"
  route_table_ids   = [for table in aws_route_table.public : table.id]
  tags              = local.dev_tags
}

resource "aws_security_group" "dev" {
  for_each    = local.dev_security_groups.descriptions
  name_prefix = "soma-376-dev-${each.key}-"
  description = each.value
  vpc_id      = aws_vpc.dev.id
  tags        = local.dev_tags
}

resource "aws_vpc_security_group_ingress_rule" "dev" {
  for_each                     = local.dev_ingress
  security_group_id            = aws_security_group.dev[each.value.group].id
  referenced_security_group_id = each.value.source == null ? null : aws_security_group.dev[each.value.source].id
  cidr_ipv4                    = each.value.source == null ? trimspace(each.value.cidr) : null
  ip_protocol                  = each.value.protocol
  from_port                    = each.value.port
  to_port                      = each.value.port
  description                  = each.value.description
}

resource "aws_vpc_security_group_egress_rule" "dev" {
  for_each                     = local.dev_egress
  security_group_id            = aws_security_group.dev[each.value.group].id
  referenced_security_group_id = each.value.destination == null ? null : aws_security_group.dev[each.value.destination].id
  cidr_ipv4                    = each.value.destination == null ? "0.0.0.0/0" : null
  ip_protocol                  = each.value.protocol
  from_port                    = each.value.port
  to_port                      = each.value.port
  description                  = each.value.description
}
