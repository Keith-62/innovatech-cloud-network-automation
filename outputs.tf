output "alb_dns_name" {
  description = "Public DNS name of the load balancer, once compute module is filled in."
  value       = module.compute.alb_dns_name
}

output "database_endpoint" {
  description = "Connection endpoint for the database, once database module is filled in."
  value       = module.database.db_endpoint
}
