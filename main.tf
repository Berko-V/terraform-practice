#######################################
# Terraform + LocalStack (via tflocal)
#######################################

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

##########################
# S3 bucket
##########################

resource "aws_s3_bucket" "demo_bucket" {
  bucket        = "devops-demo-bucket"
  force_destroy = true
}

##########################
# DynamoDB table
##########################

resource "aws_dynamodb_table" "demo_table" {
  name         = "devops-demo-table"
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
}

##########################
# IAM role for Lambda
##########################

data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda_role" {
  name               = "devops-demo-lambda-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

# Basic execution policy (logs, etc.) – simplified for LocalStack
data "aws_iam_policy_document" "lambda_policy" {
  statement {
    actions = [
      "dynamodb:PutItem",
      "dynamodb:Scan"
    ]

    resources = [aws_dynamodb_table.demo_table.arn]
  }

  statement {
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents"
    ]

    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "lambda_inline_policy" {
  name   = "devops-demo-lambda-policy"
  role   = aws_iam_role.lambda_role.id
  policy = data.aws_iam_policy_document.lambda_policy.json
}

##########################
# Lambda function
##########################

resource "aws_lambda_function" "demo_lambda" {
  function_name = "devops-demo-lambda"
  role          = aws_iam_role.lambda_role.arn
  handler       = "handler.handler"
  runtime       = "python3.11"

  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256

  environment {
    variables = {
      TABLE_NAME       = aws_dynamodb_table.demo_table.name
      DYNAMODB_ENDPOINT = "http://localhost:4566"
    }
  }
}

# Zip the lambda code
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_dir  = "${path.module}/lambda"
  output_path = "${path.module}/lambda.zip"
}

##########################
# API Gateway HTTP API → Lambda
##########################

# HTTP API (API Gateway v2)
resource "aws_apigatewayv2_api" "http_api" {
  name          = "devops-demo-http-api"
  protocol_type = "HTTP"
}

# Integration between API GW and Lambda
resource "aws_apigatewayv2_integration" "lambda_integration" {
  api_id                 = aws_apigatewayv2_api.http_api.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.demo_lambda.invoke_arn
  integration_method     = "POST"
  payload_format_version = "2.0"
}

# Default route: ANY / → Lambda
resource "aws_apigatewayv2_route" "default_route" {
  api_id    = aws_apigatewayv2_api.http_api.id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.lambda_integration.id}"
}

# Stage
resource "aws_apigatewayv2_stage" "default_stage" {
  api_id      = aws_apigatewayv2_api.http_api.id
  name        = "$default"
  auto_deploy = true
}

# Permission for API Gateway to invoke Lambda
resource "aws_lambda_permission" "apigw_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.demo_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http_api.execution_arn}/*/*"
}

##########################
# Outputs
##########################

output "s3_bucket_name" {
  value = aws_s3_bucket.demo_bucket.bucket
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.demo_table.name
}

output "lambda_name" {
  value = aws_lambda_function.demo_lambda.function_name
}

output "http_api_id" {
  value = aws_apigatewayv2_api.http_api.id
}

output "http_api_invoke_url" {
  # LocalStack exposes HTTP API via this pattern in edge endpoint
  value = "http://localhost:4566/restapis/${aws_apigatewayv2_api.http_api.id}/$default/_user_request_/"
}