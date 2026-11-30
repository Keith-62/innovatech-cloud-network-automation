# Employee Lifecycle Lambda + DynamoDB audit log (REQ-01, REQ-10). Deliberately
# the same shape as SOAR's own Lambda + API Gateway + DynamoDB (soar.tf), so
# the portal's Flask backend calls this with a plain HTTPS POST - no AWS SDK
# or credentials needed inside the k3s pod itself.

resource "aws_dynamodb_table" "employee_audit_log" {
  name         = "${var.project_name}-${var.environment}-employee-audit-log"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "event_id"

  attribute {
    name = "event_id"
    type = "S"
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-employee-audit-log"
  }
}

resource "aws_cognito_user_group" "engineering" {
  name         = "engineering"
  user_pool_id = aws_cognito_user_pool.employees.id
  description  = "Engineering job role - app access group"
}

resource "aws_cognito_user_group" "finance" {
  name         = "finance"
  user_pool_id = aws_cognito_user_pool.employees.id
  description  = "Finance job role - app access group"
}

resource "aws_cognito_user_group" "hr" {
  name         = "hr"
  user_pool_id = aws_cognito_user_pool.employees.id
  description  = "HR job role - app access group"
}

data "archive_file" "employee_lifecycle" {
  type        = "zip"
  source_dir  = "${path.module}/employee-lifecycle"
  output_path = "${path.module}/employee_lifecycle_lambda.zip"
}

resource "aws_iam_role" "employee_lifecycle" {
  name = "${var.project_name}-${var.environment}-employee-lifecycle-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })

  tags = {
    Name = "${var.project_name}-${var.environment}-employee-lifecycle-role"
  }
}

resource "aws_iam_role_policy_attachment" "employee_lifecycle_logs" {
  role       = aws_iam_role.employee_lifecycle.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "employee_lifecycle_actions" {
  name = "${var.project_name}-${var.environment}-employee-lifecycle-actions"
  role = aws_iam_role.employee_lifecycle.id

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [
      {
        Sid    = "ManageEmployeeAccounts"
        Effect = "Allow"
        Action = [
          "cognito-idp:AdminCreateUser",
          "cognito-idp:AdminAddUserToGroup",
          "cognito-idp:AdminRemoveUserFromGroup",
          "cognito-idp:AdminListGroupsForUser",
          "cognito-idp:AdminDisableUser",
        ]
        Resource = aws_cognito_user_pool.employees.arn
      },
      {
        Sid      = "WriteAuditLog"
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem"]
        Resource = aws_dynamodb_table.employee_audit_log.arn
      },
    ]
  })
}

resource "aws_lambda_function" "employee_lifecycle" {
  function_name    = "${var.project_name}-${var.environment}-employee-lifecycle"
  filename         = data.archive_file.employee_lifecycle.output_path
  source_code_hash = data.archive_file.employee_lifecycle.output_base64sha256
  handler          = "lambda_function.handler"
  runtime          = "python3.12"
  role             = aws_iam_role.employee_lifecycle.arn
  timeout          = 15 # bumped from 10s: onboard/offboard now also makes an HTTP call to Guacamole's REST API

  environment {
    variables = {
      USER_POOL_ID     = aws_cognito_user_pool.employees.id
      AUDIT_TABLE_NAME = aws_dynamodb_table.employee_audit_log.name
      # Guacamole is reached over its public NodePort (no TLS yet - same
      # documented MVP simplification as the portal frontend). Lambda runs
      # outside any VPC, so it already has internet egress to the node's
      # public IP without extra networking.
      GUACAMOLE_URL            = "http://${aws_instance.k3s_node.public_ip}:30090/guacamole"
      GUACAMOLE_ADMIN_USER     = var.guacamole_admin_user
      GUACAMOLE_ADMIN_PASSWORD = var.guacamole_admin_password
      GUACAMOLE_VNC_PASSWORD   = var.guacamole_vnc_password
    }
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-employee-lifecycle"
  }
}

resource "aws_cloudwatch_log_group" "employee_lifecycle" {
  name              = "/aws/lambda/${aws_lambda_function.employee_lifecycle.function_name}"
  retention_in_days = 7
}

resource "aws_apigatewayv2_api" "employee_lifecycle" {
  name          = "${var.project_name}-${var.environment}-employee-lifecycle-api"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "employee_lifecycle" {
  api_id                 = aws_apigatewayv2_api.employee_lifecycle.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.employee_lifecycle.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "employee_event" {
  api_id    = aws_apigatewayv2_api.employee_lifecycle.id
  route_key = "POST /employee-event"
  target    = "integrations/${aws_apigatewayv2_integration.employee_lifecycle.id}"
}

resource "aws_apigatewayv2_stage" "employee_lifecycle" {
  api_id      = aws_apigatewayv2_api.employee_lifecycle.id
  name        = "$default"
  auto_deploy = true
}

resource "aws_lambda_permission" "employee_lifecycle_apigw" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.employee_lifecycle.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.employee_lifecycle.execution_arn}/*/*"
}
