# Least-privilege deploy role (design doc §9 / FR-011, FR-012) — the direct fix for the
# eng-review finding that the current food-manager-deploy IAM user has AdministratorAccess.
# Assumed via GitHub Actions OIDC federation, not long-lived access keys (FR-011).

data "aws_caller_identity" "current" {}

# The GitHub Actions OIDC provider is an AWS-account-global singleton (one per issuer URL).
# Exactly one environment must own it (prod, via create_github_oidc_provider = true); the
# other looks it up. `local.github_oidc_arn` resolves to whichever exists.
resource "aws_iam_openid_connect_provider" "github_actions" {
  count          = var.create_github_oidc_provider ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1", # legacy GitHub OIDC root CA thumbprint
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd", # current GitHub OIDC root CA thumbprint
  ]
}

data "aws_iam_openid_connect_provider" "github_actions" {
  count = var.create_github_oidc_provider ? 0 : 1
  url   = "https://token.actions.githubusercontent.com"
}

locals {
  github_oidc_arn = var.create_github_oidc_provider ? aws_iam_openid_connect_provider.github_actions[0].arn : data.aws_iam_openid_connect_provider.github_actions[0].arn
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

    # Restrict to this repo's own branch/PR refs.
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repo}:*"]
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
    ]
    resources = ["arn:aws:lambda:${var.aws_region}:${data.aws_caller_identity.current.account_id}:function:lambda-foodmgr-*"]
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

  statement {
    sid       = "PassRoleToCodeDeploy"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.codedeploy.arn]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["codedeploy.amazonaws.com"]
    }
  }

  statement {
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

  statement {
    sid       = "CloudWatchAndSns"
    effect    = "Allow"
    actions   = ["cloudwatch:PutMetricAlarm", "cloudwatch:DescribeAlarms", "sns:Publish"]
    resources = ["*"]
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
  name               = "role-foodmgr-codedeploy-${var.env}"
  assume_role_policy = data.aws_iam_policy_document.codedeploy_trust.json
}

resource "aws_iam_role_policy_attachment" "codedeploy_lambda" {
  role       = aws_iam_role.codedeploy.name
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
    ]
  }

  statement {
    sid       = "SecretsRead"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["arn:aws:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:secret-foodmgr-*"]
  }

  statement {
    sid       = "PublishAlarmMetrics"
    effect    = "Allow"
    actions   = ["cloudwatch:PutMetricData", "sns:Publish"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "lambda_runtime_permissions" {
  name   = "runtime-permissions"
  role   = aws_iam_role.lambda_execution.id
  policy = data.aws_iam_policy_document.lambda_runtime_permissions.json
}

output "deploy_role_arn" {
  value = aws_iam_role.deploy.arn
}

output "codedeploy_role_arn" {
  value = aws_iam_role.codedeploy.arn
}

output "lambda_execution_role_arn" {
  value = aws_iam_role.lambda_execution.arn
}
