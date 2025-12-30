terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

# -------------------------
# Variables (all-in-one MVP)
# -------------------------
variable "region" {
  type    = string
  default = "us-east-1"
}

variable "project_name" {
  type    = string
  default = "sga-cc-leadership-agent-mvp"
}

# optional: if your lambda reads an API key / CSE id from env
variable "google_api_key" {
  type      = string
  default   = ""
  sensitive = true
}

variable "google_cse_id" {
  type    = string
  default = ""
}

locals {
  name       = var.project_name
  table_name = "${var.project_name}-leads"
}

# -------------------------
# DynamoDB (brand-new table)
# -------------------------
resource "aws_dynamodb_table" "leads" {
  name         = local.table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "pk"
  range_key    = "sk"

  attribute {
    name = "pk"
    type = "S"
  }

  attribute {
    name = "sk"
    type = "S"
  }

  # handy for queries by "type" or "source" later if you add it in lambda
  global_secondary_index {
    name            = "gsi1"
    hash_key        = "sk"
    projection_type = "ALL"
  }

  tags = {
    Project = local.name
  }
}

# -------------------------
# IAM for Lambda
# -------------------------
data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda_role" {
  name               = "${local.name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy" "lambda_inline" {
  name = "${local.name}-policy"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # CloudWatch Logs
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "*"
      },
      # DynamoDB write (MVP)
      {
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:GetItem",
          "dynamodb:DescribeTable"
        ]
        Resource = aws_dynamodb_table.leads.arn
      }
    ]
  })
}

# -------------------------
# Lambda (manual zip path)
# -------------------------
resource "aws_lambda_function" "agent" {
  function_name = local.name
  role          = aws_iam_role.lambda_role.arn
  handler       = "lambda.lambda_handler"
  runtime       = "python3.12"
  timeout       = 60
  memory_size   = 256

  filename         = "${path.module}/build/${local.name}.zip"
  source_code_hash = filebase64sha256("${path.module}/build/${local.name}.zip")

  environment {
    variables = {
      REGION       = var.region
      TABLE_NAME   = aws_dynamodb_table.leads.name
      PROJECT_NAME = local.name

      GOOGLE_API_KEY = var.google_api_key
      GOOGLE_CSE_ID  = var.google_cse_id
    }
  }

  depends_on = [
    aws_iam_role_policy.lambda_inline
  ]
}

# -------------------------
# EventBridge schedule (2x/day)
# NOTE: EventBridge uses UTC.
# This is 9:00 AM ET and 9:00 PM ET during Standard Time (ET=UTC-5):
# 9:00 AM ET  => 14:00 UTC
# 9:00 PM ET  => 02:00 UTC
# -------------------------
resource "aws_cloudwatch_event_rule" "run_morning" {
  name                = "${local.name}-run-morning"
  description         = "Run ${local.name} every morning (UTC cron)."
  schedule_expression = "cron(0 14 * * ? *)"
}

resource "aws_cloudwatch_event_rule" "run_evening" {
  name                = "${local.name}-run-evening"
  description         = "Run ${local.name} every evening (UTC cron)."
  schedule_expression = "cron(0 2 * * ? *)"
}

resource "aws_cloudwatch_event_target" "target_morning" {
  rule      = aws_cloudwatch_event_rule.run_morning.name
  target_id = "${local.name}-morning"
  arn       = aws_lambda_function.agent.arn
}

resource "aws_cloudwatch_event_target" "target_evening" {
  rule      = aws_cloudwatch_event_rule.run_evening.name
  target_id = "${local.name}-evening"
  arn       = aws_lambda_function.agent.arn
}

resource "aws_lambda_permission" "allow_events_morning" {
  statement_id  = "AllowExecutionFromEventBridgeMorning-${local.name}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.agent.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.run_morning.arn
}

resource "aws_lambda_permission" "allow_events_evening" {
  statement_id  = "AllowExecutionFromEventBridgeEvening-${local.name}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.agent.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.run_evening.arn
}

# -------------------------
# Outputs
# -------------------------
output "lambda_name" {
  value = aws_lambda_function.agent.function_name
}

output "dynamodb_table" {
  value = aws_dynamodb_table.leads.name
}

output "event_rules" {
  value = [
    aws_cloudwatch_event_rule.run_morning.name,
    aws_cloudwatch_event_rule.run_evening.name
  ]
}
