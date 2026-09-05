# Post-deploy verification + auto-rollback (design doc §9, spec 013 US3/FR-005/FR-006) —
# the capability that doesn't exist today (CLAUDE.md: nothing checks a deploy worked).

resource "aws_sns_topic" "alerts" {
  name = "sns-foodmgr-alerts-${var.env}"
}

resource "aws_sns_topic_subscription" "alerts_email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

variable "alert_email" {
  description = "Email address for deploy-failure/error-rate alerts."
  type        = string
}

# Smoke-test Lambda: EventBridge-scheduled, not CloudWatch Synthetics (performance issue
# 1 — near-$0 vs. ~$10/mo at a useful cadence for a check that doesn't need a managed UI).
resource "aws_lambda_function" "smoke_test" {
  function_name = "lambda-foodmgr-smoke-${var.env}-${local.region_label}"
  role          = aws_iam_role.lambda_execution.arn
  handler       = "FoodManager.SmokeTest::FoodManager.SmokeTest.Function::FunctionHandler"
  runtime       = "provided.al2023" # AWS has no managed "dotnet10" runtime yet (validated via terraform validate against the aws provider's schema) — .NET 10 Lambdas use the custom runtime (provided.al2023) via Amazon.Lambda.RuntimeSupport's self-contained bootstrap
  timeout       = 30
  memory_size   = 256

  filename         = "${path.module}/placeholder.zip"
  source_code_hash = filebase64sha256("${path.module}/placeholder.zip")

  environment {
    variables = {
      API_BASE_URL   = aws_apigatewayv2_stage.default.invoke_url
      ALARM_SNS_ARN  = aws_sns_topic.alerts.arn
      ALEXA_SKILL_ID = "amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4"
    }
  }

  lifecycle {
    ignore_changes = [filename, source_code_hash]
  }
}

resource "aws_cloudwatch_event_rule" "smoke_test_schedule" {
  name                = "evb-foodmgr-smoke-schedule-${var.env}"
  schedule_expression = "rate(15 minutes)"
}

resource "aws_cloudwatch_event_target" "smoke_test_target" {
  rule      = aws_cloudwatch_event_rule.smoke_test_schedule.name
  target_id = "smoke-test-lambda"
  arn       = aws_lambda_function.smoke_test.arn
}

resource "aws_lambda_permission" "eventbridge_invoke_smoke_test" {
  statement_id  = "AllowEventBridgeInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.smoke_test.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.smoke_test_schedule.arn
}

# Alarms — smoke-test failures and API Lambda error rate/cold-start visibility (decision 7).
resource "aws_cloudwatch_metric_alarm" "smoke_test_errors" {
  alarm_name          = "cw-alarm-foodmgr-smoke-errors-${var.env}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 900 # matches the 15-minute schedule
  statistic           = "Sum"
  threshold           = 0
  alarm_actions       = [aws_sns_topic.alerts.arn]
  dimensions = {
    FunctionName = aws_lambda_function.smoke_test.function_name
  }
}

resource "aws_cloudwatch_metric_alarm" "api_error_rate" {
  alarm_name          = "cw-alarm-foodmgr-api-errors-${var.env}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  alarm_actions       = [aws_sns_topic.alerts.arn]
  dimensions = {
    FunctionName = aws_lambda_function.api.function_name
  }
}

# Cold-start visibility (decision 7) — informational only, not an alarm gate. Watch this
# metric before deciding whether TODOS.md's provisioned-concurrency follow-up is needed.
resource "aws_cloudwatch_metric_alarm" "api_init_duration_watch" {
  alarm_name          = "cw-alarm-foodmgr-api-init-duration-watch-${var.env}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "Duration"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Maximum"
  threshold           = 5000 # ms — informational threshold, not Alexa's 8s deadline (different Lambda)
  alarm_actions       = [aws_sns_topic.alerts.arn]
  treat_missing_data  = "notBreaching"
  dimensions = {
    FunctionName = aws_lambda_function.api.function_name
  }
}

# CodeDeploy canary/linear traffic shift, auto-rollback on the api_error_rate alarm
# (design doc §9 — "[Layer 1]", AWS's own built-in Lambda deployment mechanism).
resource "aws_codedeploy_app" "api" {
  name             = "foodmgr-api-${var.env}"
  compute_platform = "Lambda"
}

resource "aws_codedeploy_deployment_group" "api" {
  app_name               = aws_codedeploy_app.api.name
  deployment_group_name  = "foodmgr-api-${var.env}"
  service_role_arn       = aws_iam_role.deploy.arn
  deployment_config_name = "CodeDeployDefault.LambdaCanary10Percent5Minutes"

  auto_rollback_configuration {
    enabled = true
    events  = ["DEPLOYMENT_FAILURE", "DEPLOYMENT_STOP_ON_ALARM"]
  }

  alarm_configuration {
    enabled = true
    alarms  = [aws_cloudwatch_metric_alarm.api_error_rate.alarm_name]
  }
}
