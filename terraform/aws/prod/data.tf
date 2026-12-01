resource "aws_db_subnet_group" "aurora" {
  name        = "soma-376-prod-aurora"
  description = "Subnets for Aurora database"
  subnet_ids  = [aws_subnet.prod["db-1"].id, aws_subnet.prod["db-2"].id]
  tags        = local.tags
}

# Secrets Manager의 서버 측 생성과 CloudFormation 동적 참조가 필요한 Aurora 초기화만 위임한다.
resource "aws_cloudformation_stack" "aurora_credentials" {
  name          = "soma-376-prod-aurora-credentials"
  template_body = file("${path.module}/aurora-credentials.json")
  parameters = {
    DbSubnetGroup = aws_db_subnet_group.aurora.name
    DbSg          = aws_security_group.prod["aurora"].id
  }
  tags = local.tags
}

resource "aws_rds_cluster_instance" "writer" {
  identifier          = "soma-376-prod-aurora-writer"
  cluster_identifier  = aws_cloudformation_stack.aurora_credentials.outputs.ClusterIdentifier
  instance_class      = "db.serverless"
  engine              = "aurora-postgresql"
  availability_zone   = var.availability_zones[0]
  promotion_tier      = 0
  publicly_accessible = false
  tags                = local.tags
}

resource "aws_s3_bucket" "private" {
  provider      = aws.s3
  for_each      = toset(["raw-signals", "frontend"])
  bucket_prefix = "soma-376-prod-${each.key}-"
  force_destroy = true
  tags          = local.tags
}

resource "aws_s3_bucket_public_access_block" "private" {
  provider                = aws.s3
  for_each                = aws_s3_bucket.private
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "raw_signals" {
  provider = aws.s3
  bucket   = aws_s3_bucket.private["raw-signals"].id
  rule {
    id     = "expire-raw-signals"
    status = "Enabled"
    filter {}
    expiration {
      days = 30
    }
  }
}
