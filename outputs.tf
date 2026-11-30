output "alb_dns_name" {
  value = aws_lb.web.dns_name
}

output "ecs_cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "database_endpoint" {
  value = aws_db_instance.main.endpoint
}

output "soar_webhook_url" {
  value = "${trimsuffix(aws_apigatewayv2_stage.soar.invoke_url, "/")}/soar-event"
}

output "k3s_node_public_ip" {
  value = aws_instance.k3s_node.public_ip
}

output "portal_frontend_ecr_url" {
  value = aws_ecr_repository.portal_frontend.repository_url
}

output "portal_backend_ecr_url" {
  value = aws_ecr_repository.portal_backend.repository_url
}

output "employee_lifecycle_api_url" {
  value = "${trimsuffix(aws_apigatewayv2_stage.employee_lifecycle.invoke_url, "/")}/employee-event"
}

output "cognito_user_pool_id" {
  value = aws_cognito_user_pool.employees.id
}

output "guacamole_url" {
  value = "http://${aws_instance.k3s_node.public_ip}:30090/guacamole/"
}

output "k3s_node_instance_id" {
  value = aws_instance.k3s_node.id
}

output "deploy_manifests_bucket" {
  value = aws_s3_bucket.deploy_manifests.id
}
