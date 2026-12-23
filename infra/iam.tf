# Least-privilege deploy role (design doc §9 / FR-011, FR-012) — the direct fix for the
# eng-review finding that the current food-manager-deploy IAM user has AdministratorAccess.
# Assumed via GitHub Actions OIDC federation, not long-lived access keys (FR-011).

data "aws_caller_identity" "current" {}

# The GitHub Actions OIDC provider is an AWS-account-global singleton (one per issuer URL),
# shared by every environment — so it's account plumbing, created once by
# infra/scripts/bootstrap-state.sh (alongside the Terraform state bucket), not owned by
# either env's state. Both dev and prod just look it up.
data "aws_iam_openid_connect_provider" "github_actions" {
  url = "https://token.actions.githubusercontent.com"
}

locals {
  github_oidc_arn = data.aws_iam_openid_connect_provider.github_actions.arn
}

data "aws_iam_policy_document" "github_actions_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Only deploy jobs for this env (Deploy to Dev / Promote to Prod / Deploy Alexa Skill,
    # which run in these GitHub environments) and runs on main (the daily status report).
    # PR and feature-branch runs cannot assume the role.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_repo}:environment:api-${var.env}",
        "repo:${var.github_repo}:environment:alexa-${var.env}",
        "repo:${var.github_repo}:ref:refs/heads/main",
      ]
    }
  }
}

resource "aws_iam_role" "deploy" {
  name               = "role-foodmgr-deploy-${var.env}"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
}

data "aws_iam_policy_document" "deploy_permissions" {
  statement {
    sid    = "LambdaDeploy"
    effect = "Allow"
    actions = [
      "lambda:UpdateFunctionCode",
      "lambda:UpdateFunctionConfiguration",
      "lambda:GetFunction",
      "lambda:PublishVersion",
      "lambda:CreateAlias",
      "lambda:UpdateAlias",
      "lambda:GetAlias",
      "lambda:InvokeFunction", # deploy-stage.yml post-deploy smoke test
    ]
    resources = ["arn:aws:lambda:${var.aws_region}:${data.aws_caller_identity.current.account_id}:function:lambda-foodmgr-*-${var.env}-*"]
  }

  statement {
    sid    = "DynamoDbAccess"
    effect = "Allow"
    actions = [
      "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem",
      "dynamodb:Query", "dynamodb:TransactWriteItems", "dynamodb:BatchWriteItem",
    ]
    resources = [
      aws_dynamodb_table.core.arn,
      "${aws_dynamodb_table.core.arn}/index/*",
      aws_dynamodb_table.errors.arn,
    ]
  }

  statement {
    sid       = "PassRoleToLambda"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.lambda_execution.arn]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }

  dynamic "statement" {
    for_each = var.enable_canary_deploy ? [1] : []
    content {
      sid       = "PassRoleToCodeDeploy"
      effect    = "Allow"
      actions   = ["iam:PassRole"]
      resources = [aws_iam_role.codedeploy[0].arn]
      condition {
        test     = "StringEquals"
        variable = "iam:PassedToService"
        values   = ["codedeploy.amazonaws.com"]
      }
    }
  }

  dynamic "statement" {
    for_each = var.enable_canary_deploy ? [1] : []
    content {
      sid    = "CodeDeployCanaryShift"
      effect = "Allow"
      actions = [
        "codedeploy:CreateDeployment",
        "codedeploy:GetDeployment",
        "codedeploy:GetDeploymentConfig",
        "codedeploy:GetApplicationRevision",
        "codedeploy:RegisterApplicationRevision",
        "codedeploy:GetDeploymentGroup",
      ]
      resources = ["*"]
    }
  }

  statement {
    sid       = "CloudWatchAndSns"
    effect    = "Allow"
    actions   = ["cloudwatch:PutMetricAlarm", "cloudwatch:DescribeAlarms", "sns:Publish"]
    resources = ["*"]
  }

  # The Alexa skill deploy (deploy/alexa/deploy-skill.ps1, run by .github/workflows/deploy-alexa.yml)
  # reads the OAuth client for the account-linking update from Secrets Manager rather than
  # from repo secrets.
  statement {
    sid       = "AlexaOAuthSecretRead"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["arn:aws:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:secret-foodmgr-alexa-oauth-*"]
  }
}

# CodeDeploy's own service role — assumed by CodeDeploy (NOT by GitHub Actions) to perform
# the Lambda alias traffic shift. The GitHub-OIDC deploy role above cannot serve this
# purpose: CodeDeploy requires a role it can assume via codedeploy.amazonaws.com.
data "aws_iam_policy_document" "codedeploy_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codedeploy.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "codedeploy" {
  count              = var.enable_canary_deploy ? 1 : 0
  name               = "role-foodmgr-codedeploy-${var.env}"
  assume_role_policy = data.aws_iam_policy_document.codedeploy_trust.json
}

resource "aws_iam_role_policy_attachment" "codedeploy_lambda" {
  count      = var.enable_canary_deploy ? 1 : 0
  role       = aws_iam_role.codedeploy[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSCodeDeployRoleForLambdaLimited"
}

resource "aws_iam_role_policy" "deploy_permissions" {
  name   = "deploy-permissions"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.deploy_permissions.json
}

# Lambda execution role — what the functions themselves assume at runtime, separate from
# the deploy role above (design doc §9: "never AdministratorAccess" applies to both).
data "aws_iam_policy_document" "lambda_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda_execution" {
  name               = "role-foodmgr-lambda-exec-${var.env}"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

resource "aws_iam_role_policy_attachment" "lambda_basic_execution" {
  role       = aws_iam_role.lambda_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

data "aws_iam_policy_document" "lambda_runtime_permissions" {
  statement {
    sid    = "DynamoDbAccess"
    effect = "Allow"
    actions = [
      "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem",
      "dynamodb:Query", "dynamodb:TransactWriteItems",
    ]
    resources = [
      aws_dynamodb_table.core.arn,
      "${aws_dynamodb_table.core.arn}/index/*",
      aws_dynamodb_table.errors.arn,
    ]
  }

  statement {
    sid       = "SecretsRead"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["arn:aws:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:secret-foodmgr-*-${var.env}-*"]
  }

  statement {
    sid       = "PublishAlarmMetrics"
    effect    = "Allow"
    actions   = ["cloudwatch:PutMetricData", "sns:Publish"]
    resources = ["*"]
  }

  # Email sign-in codes (spec 030): send only, only from the one verified identity and through
  # its configuration set. Absent while email sign-in is disabled (no from-address).
  dynamic "statement" {
    for_each = local.email_sign_in_enabled ? [1] : []
    content {
      sid     = "SesSendSignInCodes"
      effect  = "Allow"
      actions = ["ses:SendEmail"]
      resources = [
        aws_sesv2_email_identity.from_address[0].arn,
        aws_sesv2_configuration_set.sign_in[0].arn,
      ]
    }
  }
}

resource "aws_iam_role_policy" "lambda_runtime_permissions" {
  name   = "runtime-permissions"
  role   = aws_iam_role.lambda_execution.id
  policy = data.aws_iam_policy_document.lambda_runtime_permissions.json
}

# Categorisation quality data (spec 033). Its own policy, not a line in runtime-permissions: that one
# references the SES sender identity, which dev and prod state both hold, so targeting it would move
# prod's sender to the dev configuration set (RELEASE-CHECKLIST.md, "Untangle the shared SES sender").
data "aws_iam_policy_document" "lambda_catquality_permissions" {
  statement {
    sid    = "CategorisationQualityAccess"
    effect = "Allow"
    # All a deployed API calls here: put a record or salt, read the salt, count a sender. Query,
    # Scan and Delete are Development-only; the report uses the maintainer's own credentials.
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.catquality.arn]
  }
}

resource "aws_iam_role_policy" "lambda_catquality_permissions" {
  name   = "catquality-permissions"
  role   = aws_iam_role.lambda_execution.id
  policy = data.aws_iam_policy_document.lambda_catquality_permissions.json
}

output "deploy_role_arn" {
  value = aws_iam_role.deploy.arn
}

output "codedeploy_role_arn" {
  value = var.enable_canary_deploy ? aws_iam_role.codedeploy[0].arn : null
}

output "lambda_execution_role_arn" {
  value = aws_iam_role.lambda_execution.arn
}
