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

# Smoke-test Lambda: EventBridge-scheduled, not CloudWatch Synthetics (performance issue
# 1 — near-$0 vs. ~$10/mo at a useful cadence for a check that doesn't need a managed UI).
resource "aws_lambda_function" "smoke_test" {
  function_name = "lambda-foodmgr-smoke-${var.env}-${local.region_label}"
  role          = aws_iam_role.lambda_execution.arn
  handler       = "FoodManager.SmokeTest" # provided.al2023 custom runtime: bootstrap assembly (see src/FoodManager.SmokeTest/Bootstrap.cs)
  runtime       = "provided.al2023"       # AWS has no managed "dotnet10" runtime yet — .NET 10 Lambdas use the custom runtime (provided.al2023) via Amazon.Lambda.RuntimeSupport's self-contained bootstrap
  timeout       = 30
  memory_size   = 256

  filename         = "${path.module}/placeholder.zip"
  source_code_hash = filebase64sha256("${path.module}/placeholder.zip")

  environment {
    variables = {
      API_BASE_URL   = aws_apigatewayv2_stage.default.invoke_url
      ALARM_SNS_ARN  = aws_sns_topic.alerts.arn
      ALEXA_SKILL_ID = var.alexa_skill_id
      # Empty means the data-path check is skipped — see var.synthetic_household_id.
      SYNTHETIC_HOUSEHOLD_ID = var.synthetic_household_id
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
  count            = var.enable_canary_deploy ? 1 : 0
  name             = "foodmgr-api-${var.env}"
  compute_platform = "Lambda"
}

resource "aws_codedeploy_deployment_group" "api" {
  count                  = var.enable_canary_deploy ? 1 : 0
  app_name               = aws_codedeploy_app.api[0].name
  deployment_group_name  = "foodmgr-api-${var.env}"
  service_role_arn       = aws_iam_role.codedeploy[0].arn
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

# ── Error visibility ─────────────────────────────────────────────────────────────────────────
# ASP.NET Core's exception handler turns an unhandled exception into a 500 *response*, so the
# Lambda "Errors" metric (api_error_rate above) never increments for it. These cover that gap.

# Explicitly managed log groups: sets retention (the implicit ones never expire) and guarantees
# the group exists before the metric filters below attach to it. If a group already exists in the
# account (it does once a function has run), import it before the first apply, e.g.:
#   terraform import aws_cloudwatch_log_group.api   /aws/lambda/lambda-foodmgr-api-<env>-euw1
#   terraform import aws_cloudwatch_log_group.alexa /aws/lambda/lambda-foodmgr-alexa-<env>-euw1
#   terraform import aws_cloudwatch_log_group.smoke /aws/lambda/lambda-foodmgr-smoke-<env>-euw1
resource "aws_cloudwatch_log_group" "api" {
  name              = "/aws/lambda/${aws_lambda_function.api.function_name}"
  retention_in_days = var.log_retention_days
}

resource "aws_cloudwatch_log_group" "alexa" {
  name              = "/aws/lambda/${aws_lambda_function.alexa.function_name}"
  retention_in_days = var.log_retention_days
}

resource "aws_cloudwatch_log_group" "smoke" {
  name              = "/aws/lambda/${aws_lambda_function.smoke_test.function_name}"
  retention_in_days = var.log_retention_days
}

# Every server exception and client-forwarded error is logged as a "logged-event" line tagged
# origin=server or origin=client (Services/CloudWatchLogEventSink.cs; the Alexa Lambda writes the
# same shape). Server errors page; client reports are expected background noise, so they are only
# counted and alarmed on a volume spike.
resource "aws_cloudwatch_log_metric_filter" "api_server_errors" {
  name           = "foodmgr-server-errors-${var.env}"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "\"logged-event\" -\"origin=client\""

  metric_transformation {
    name          = "ServerErrorEvents"
    namespace     = "FoodManager/Errors"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_log_metric_filter" "alexa_server_errors" {
  name           = "foodmgr-alexa-server-errors-${var.env}"
  log_group_name = aws_cloudwatch_log_group.alexa.name
  pattern        = "\"logged-event\""

  metric_transformation {
    name          = "ServerErrorEvents"
    namespace     = "FoodManager/Errors"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_log_metric_filter" "client_errors" {
  name           = "foodmgr-client-errors-${var.env}"
  log_group_name = aws_cloudwatch_log_group.api.name
  pattern        = "\"logged-event\" \"origin=client\""

  metric_transformation {
    name          = "ClientErrorEvents"
    namespace     = "FoodManager/Errors"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "server_error_events" {
  alarm_name          = "cw-alarm-foodmgr-server-errors-${var.env}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "ServerErrorEvents"
  namespace           = "FoodManager/Errors"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

# Client reports arrive continuously from real devices; alarm only on a spike (a new crash loop or
# a bad release), not on every report. The reports themselves are queryable in CloudWatch Logs
# Insights: filter @message like /origin=client/.
resource "aws_cloudwatch_metric_alarm" "client_error_spike" {
  alarm_name          = "cw-alarm-foodmgr-client-error-spike-${var.env}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "ClientErrorEvents"
  namespace           = "FoodManager/Errors"
  period              = 900
  statistic           = "Sum"
  threshold           = 25
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

# API Gateway-level 5xx: catches 500s returned by the handler as well as integration failures.
resource "aws_cloudwatch_metric_alarm" "api_gateway_5xx" {
  alarm_name          = "cw-alarm-foodmgr-apigw-5xx-${var.env}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "5xx"
  namespace           = "AWS/ApiGateway"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  dimensions = {
    ApiId = aws_apigatewayv2_api.http_api.id
  }
}

# Throttling shows up to the app as HTTP 503 "Service Unavailable" but never as a Lambda "Errors"
# datapoint, so name it directly. The usual cause is the account-wide concurrent-executions quota
# (new accounts start at 10) being exceeded by a burst of simultaneous requests.
resource "aws_cloudwatch_metric_alarm" "api_throttles" {
  alarm_name          = "cw-alarm-foodmgr-api-throttles-${var.env}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Throttles"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  dimensions = {
    FunctionName = aws_lambda_function.api.function_name
  }
}

resource "aws_cloudwatch_metric_alarm" "alexa_throttles" {
  alarm_name          = "cw-alarm-foodmgr-alexa-throttles-${var.env}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Throttles"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  dimensions = {
    FunctionName = aws_lambda_function.alexa.function_name
  }
}

# The Alexa Lambda had no alarm at all — a failing voice path was invisible.
resource "aws_cloudwatch_metric_alarm" "alexa_error_rate" {
  alarm_name          = "cw-alarm-foodmgr-alexa-errors-${var.env}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  dimensions = {
    FunctionName = aws_lambda_function.alexa.function_name
  }
}
