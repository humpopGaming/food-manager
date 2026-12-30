# Lambda function definitions (design doc §4). Code is deployed separately (dotnet lambda
# package + update-function-code, see quickstart.md) — these resources own the function
# shell/config/alias, not the deployment package itself, matching how a `filename`/
# `s3_key` placeholder is expected to be replaced by the actual deploy step.

locals {
  # NAMING.md short region codes (euw1 / use1 / uks1 …), not the "euwest1" that a naive
  # replace(region, "-", "") produces. Falls back to the stripped form for regions not listed.
  region_labels = {
    "eu-west-1" = "euw1"
    "eu-west-2" = "euw2"
    "us-east-1" = "use1"
  }
  region_label = lookup(local.region_labels, var.aws_region, replace(var.aws_region, "-", ""))
}

resource "aws_lambda_function" "api" {
  function_name = "lambda-foodmgr-api-${var.env}-${local.region_label}"
  role          = aws_iam_role.lambda_execution.arn
  handler       = "FoodManager.Api" # provided.al2023 custom runtime: handler is the bootstrap assembly. FoodManager.Api uses AddAWSLambdaHosting (Amazon.Lambda.AspNetCoreServer.Hosting), not a LambdaEntryPoint class.
  runtime       = "provided.al2023" # AWS has no managed "dotnet10" runtime yet — .NET 10 Lambdas use the custom runtime (provided.al2023) via Amazon.Lambda.RuntimeSupport's self-contained bootstrap
  timeout       = 29                # API Gateway HTTP API's fixed integration timeout ceiling (research.md)
  memory_size   = 1024              # ASP.NET Core cold start maxed 512MB under `sam local invoke` (T039); 1024 also raises the CPU share, cutting cold-start latency
  publish       = true              # required for the CodeDeploy alias/canary shift in monitoring.tf

  # Placeholder — real deploys overwrite this via `aws lambda update-function-code`
  # (quickstart.md); Terraform only owns the function's existence/config, not its code,
  # so `terraform apply` never clobbers a real deployment's code with an empty stub.
  filename         = "${path.module}/placeholder.zip"
  source_code_hash = filebase64sha256("${path.module}/placeholder.zip")

  environment {
    variables = {
      ASPNETCORE_ENVIRONMENT           = "Production"
      DYNAMODB_TABLE_NAME              = aws_dynamodb_table.core.name
      Storage__Backend                 = "DynamoDb"
      Storage__DynamoDbTableName       = aws_dynamodb_table.core.name
      Storage__DynamoDbErrorsTableName = aws_dynamodb_table.errors.name
      # Categorisation quality data (spec 033).
      Storage__DynamoDbCategorisationTableName = aws_dynamodb_table.catquality.name
      # api_endpoint (not the stage's invoke_url) to avoid a dependency cycle: the stage
      # depends on the integration -> alias -> this function. For the $default stage the two
      # URLs are identical (https://{api-id}.execute-api.{region}.amazonaws.com).
      Server__BaseUrl              = aws_apigatewayv2_api.http_api.api_endpoint
      Alexa__SkillId               = var.alexa_skill_id
      Secrets__GoogleOAuthSecretId = aws_secretsmanager_secret.google_oauth.arn
      Secrets__AlexaOAuthSecretId  = aws_secretsmanager_secret.alexa_oauth.arn

      # Spec 030 sign-in. Each secret is optional and best-effort at startup (a container with no
      # value yet only leaves that method unavailable).
      Secrets__MicrosoftOAuthSecretId = aws_secretsmanager_secret.microsoft_oauth.arn
      Secrets__AmazonLwaSecretId      = aws_secretsmanager_secret.amazon_lwa.arn
      Secrets__EmailCodeHmacSecretId  = aws_secretsmanager_secret.email_code_hmac.arn
      EmailCode__Sender               = "Ses"
      EmailCode__FromAddress          = var.email_from_address
      EmailCode__SesConfigurationSet  = local.email_sign_in_enabled ? aws_sesv2_configuration_set.sign_in[0].configuration_set_name : ""
    }
  }

  lifecycle {
    ignore_changes = [filename, source_code_hash] # code lifecycle owned by the deploy pipeline, not Terraform
  }
}

resource "aws_lambda_alias" "api_live" {
  name             = "live"
  function_name    = aws_lambda_function.api.function_name
  function_version = aws_lambda_function.api.version

  lifecycle {
    ignore_changes = [function_version] # CodeDeploy shifts this during a canary rollout
  }
}

resource "aws_lambda_function" "alexa" {
  function_name = "lambda-foodmgr-alexa-${var.env}-${local.region_label}"
  role          = aws_iam_role.lambda_execution.arn
  handler       = "FoodManager.AlexaLambda" # provided.al2023 custom runtime: bootstrap assembly (see src/FoodManager.AlexaLambda/Bootstrap.cs)
  runtime       = "provided.al2023"         # AWS has no managed "dotnet10" runtime yet — .NET 10 Lambdas use the custom runtime (provided.al2023) via Amazon.Lambda.RuntimeSupport's self-contained bootstrap
  timeout       = 7                         # well under Alexa's 8s hard deadline — this is the thin, fast-cold-start path
  memory_size   = 1024                      # CPU scales with memory: at 256 a cold first request took ~4.5s (issue #169). It uses ~100MB; the extra is bought for speed
  publish       = true

  filename         = "${path.module}/placeholder.zip"
  source_code_hash = filebase64sha256("${path.module}/placeholder.zip")

  environment {
    variables = {
      DYNAMODB_TABLE_NAME        = aws_dynamodb_table.core.name
      DYNAMODB_ERRORS_TABLE_NAME = aws_dynamodb_table.errors.name
    }
  }

  lifecycle {
    ignore_changes = [filename, source_code_hash]
  }
}

# Alexa grants this function invoke permission scoped to the specific skill id — the
# mechanism that makes Alexa's own signature/timestamp validation unnecessary for a
# direct Lambda-ARN endpoint (design doc §4).
#
# The scoping (event_source_token) is prod-only. In dev it is omitted: skill *creation*
# validates that the target Lambda already grants the new skill invoke permission, but
# that permission can't name the skill id until the skill exists — a deadlock. An unscoped
# dev permission breaks it; runtime access still requires a valid linked-account token, so
# an unrelated Alexa skill hitting the dev Lambda gets nothing.
resource "aws_lambda_permission" "alexa_invoke" {
  statement_id       = "AllowAlexaSkillInvoke"
  action             = "lambda:InvokeFunction"
  function_name      = aws_lambda_function.alexa.function_name
  principal          = "alexa-appkit.amazon.com"
  event_source_token = var.env == "prod" ? var.alexa_skill_id : null
}

resource "aws_apigatewayv2_api" "http_api" {
  name          = "apigw-foodmgr-${var.env}-${local.region_label}"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "api_lambda" {
  api_id                 = aws_apigatewayv2_api.http_api.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_alias.api_live.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "default" {
  api_id    = aws_apigatewayv2_api.http_api.id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.api_lambda.id}"
}

# POST /events is unauthenticated (devices report errors before/without sign-in), so it gets its
# own route with tight throttling — a flood can't run up log volume or trigger alarm noise.
resource "aws_apigatewayv2_route" "events" {
  api_id    = aws_apigatewayv2_api.http_api.id
  route_key = "POST /events"
  target    = "integrations/${aws_apigatewayv2_integration.api_lambda.id}"
}

# POST /categorisation/shared-names (spec 033) is unauthenticated on purpose (nothing identifies the
# sender), so it is throttled like /events.
resource "aws_apigatewayv2_route" "shared_names" {
  api_id    = aws_apigatewayv2_api.http_api.id
  route_key = "POST /categorisation/shared-names"
  target    = "integrations/${aws_apigatewayv2_integration.api_lambda.id}"
}

# Invite codes are five digits. The API limits wrong guesses per device and per IP; this caps
# redeem attempts across everyone, so many IPs together still can't try codes quickly.
# Real use is a handful of redeems a day.
resource "aws_apigatewayv2_route" "invite_redeem" {
  api_id    = aws_apigatewayv2_api.http_api.id
  route_key = "POST /invites/{code}/redeem"
  target    = "integrations/${aws_apigatewayv2_integration.api_lambda.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http_api.id
  name        = "$default"
  auto_deploy = true

  route_settings {
    route_key              = aws_apigatewayv2_route.events.route_key
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }

  route_settings {
    route_key              = aws_apigatewayv2_route.shared_names.route_key
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }

  route_settings {
    route_key              = aws_apigatewayv2_route.invite_redeem.route_key
    throttling_burst_limit = 5
    throttling_rate_limit  = 1
  }
}

resource "aws_lambda_permission" "apigw_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_alias.api_live.function_name
  qualifier     = aws_lambda_alias.api_live.name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http_api.execution_arn}/*/*"
}

output "api_gateway_url" {
  value = aws_apigatewayv2_stage.default.invoke_url
}
