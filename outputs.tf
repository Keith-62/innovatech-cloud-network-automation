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
