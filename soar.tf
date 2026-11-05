resource "aws_dynamodb_table" "soar_events" {
  name         = "${var.project_name}-${var.environment}-soar-events"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "event_id"

  attribute {
    name = "event_id"
    type = "S"
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-soar-events"
  }
}

resource "aws_network_acl" "public" {
  vpc_id     = aws_vpc.main.id
  subnet_ids = aws_subnet.public[*].id

  ingress {
    rule_no    = 200
    protocol   = "-1"
    action     = "allow"
    cidr_block = "0.0.0.0/0"
    from_port  = 0
    to_port    = 0
  }

  egress {
    rule_no    = 200
    protocol   = "-1"
    action     = "allow"
    cidr_block = "0.0.0.0/0"
    from_port  = 0
    to_port    = 0
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-public-nacl"
  }

  lifecycle {
    ignore_changes = [ingress, egress]
  }
}

data "aws_sns_topic" "alerts" {
  name = "innovatech-alerts"
}

resource "aws_iam_role" "soar_lambda" {
  name = "${var.project_name}-${var.environment}-soar-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })

  tags = {
    Name = "${var.project_name}-${var.environment}-soar-lambda-role"
  }
}

resource "aws_iam_role_policy_attachment" "soar_lambda_logs" {
  role       = aws_iam_role.soar_lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "soar_lambda_actions" {
  name = "${var.project_name}-${var.environment}-soar-lambda-actions"
  role = aws_iam_role.soar_lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "WriteEventLog"
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem"]
        Resource = aws_dynamodb_table.soar_events.arn
      },
      {
        Sid      = "NotifyViaSns"
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = data.aws_sns_topic.alerts.arn
      },
      {
        Sid      = "ManageSoarBlockRule"
        Effect   = "Allow"
        Action   = ["ec2:CreateNetworkAclEntry", "ec2:DeleteNetworkAclEntry"]
        Resource = aws_network_acl.public.arn
      },
      {
        Sid      = "DescribeNetworkAcls"
        Effect   = "Allow"
        Action   = ["ec2:DescribeNetworkAcls"]
        Resource = "*"
      }
    ]
  })
}

data "archive_file" "soar_lambda" {
  type        = "zip"
  source_dir  = "${path.module}/soar"
  output_path = "${path.module}/soar_lambda.zip"
}

resource "aws_lambda_function" "soar" {
  function_name    = "${var.project_name}-${var.environment}-soar-rule-engine"
  filename         = data.archive_file.soar_lambda.output_path
  source_code_hash = data.archive_file.soar_lambda.output_base64sha256
  handler          = "lambda_function.handler"
  runtime          = "python3.12"
  role             = aws_iam_role.soar_lambda.arn
  timeout          = 10

  environment {
    variables = {
      EVENTS_TABLE   = aws_dynamodb_table.soar_events.name
      SNS_TOPIC_ARN  = data.aws_sns_topic.alerts.arn
      NETWORK_ACL_ID = aws_network_acl.public.id
    }
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-soar-rule-engine"
  }
}

resource "aws_apigatewayv2_api" "soar" {
  name          = "${var.project_name}-${var.environment}-soar-api"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "soar" {
  api_id                 = aws_apigatewayv2_api.soar.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.soar.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "soar_event" {
  api_id    = aws_apigatewayv2_api.soar.id
  route_key = "POST /soar-event"
  target    = "integrations/${aws_apigatewayv2_integration.soar.id}"
}

resource "aws_apigatewayv2_stage" "soar" {
  api_id      = aws_apigatewayv2_api.soar.id
  name        = "$default"
  auto_deploy = true
}

resource "aws_lambda_permission" "apigw" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.soar.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.soar.execution_arn}/*/*"
}
