# Central identity provider (REQ-10). The portal authenticates employees
# against this User Pool over OIDC instead of Flask handling logins itself.

resource "aws_cognito_user_pool" "employees" {
  name = "${var.project_name}-${var.environment}-employees"

  password_policy {
    minimum_length                   = 8
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = false
    temporary_password_validity_days = 7
  }

  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-employees-pool"
  }
}

resource "aws_cognito_user_pool_client" "portal" {
  name                                 = "${var.project_name}-${var.environment}-portal-client"
  user_pool_id                         = aws_cognito_user_pool.employees.id
  generate_secret                      = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email", "profile"]
  allowed_oauth_flows_user_pool_client = true
  supported_identity_providers         = ["COGNITO"]
  callback_urls                        = ["https://${var.project_name}-${var.environment}-portal.example.com/callback"]
}

data "aws_caller_identity" "current" {}

resource "aws_cognito_user_pool_domain" "portal" {
  # Cognito domain prefixes are globally unique across ALL AWS accounts,
  # not just this one, so the account ID is appended to avoid a collision
  # with someone else's pool.
  domain       = "${var.project_name}-${var.environment}-portal-${data.aws_caller_identity.current.account_id}"
  user_pool_id = aws_cognito_user_pool.employees.id
}
