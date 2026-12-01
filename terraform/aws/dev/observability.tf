locals {
  dev_log_groups = {
    application   = "/eks/dev/application"
    observability = "/eks/dev/observability"
    events        = "/eks/dev/events"
  }
  dev_telemetry_metrics = jsondecode(file("${path.module}/telemetry-metrics.json"))
}

resource "aws_cloudwatch_log_group" "dev" {
  for_each          = local.dev_log_groups
  name              = each.value
  retention_in_days = 14
  skip_destroy      = each.key != "application"
  tags              = local.dev_tags
}

resource "aws_cloudwatch_log_metric_filter" "dev_telemetry" {
  for_each       = local.dev_telemetry_metrics
  name           = each.key
  pattern        = each.value.pattern
  log_group_name = aws_cloudwatch_log_group.dev["application"].name

  metric_transformation {
    name      = each.key
    namespace = "Pulsemetry/Dev/Telemetry"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "dev_telemetry" {
  for_each            = local.dev_telemetry_metrics
  alarm_name          = each.value.alarm_name
  alarm_description   = each.value.description
  comparison_operator = "GreaterThanOrEqualToThreshold"
  datapoints_to_alarm = 1
  evaluation_periods  = 1
  metric_name         = aws_cloudwatch_log_metric_filter.dev_telemetry[each.key].metric_transformation[0].name
  namespace           = "Pulsemetry/Dev/Telemetry"
  period              = 300
  statistic           = "Sum"
  threshold           = each.value.threshold
  treat_missing_data  = "notBreaching"
  tags                = local.dev_tags
}
