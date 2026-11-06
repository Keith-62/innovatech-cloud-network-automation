variable "project_name" {
  type    = string
  default = "innovatech"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "aws_region" {
  type    = string
  default = "eu-central-1"
}

variable "db_username" {
  type = string
}

variable "db_password" {
  type      = string
  sensitive = true
}

variable "db_instance_class" {
  type    = string
  default = "db.t3.micro"
}

variable "db_allocated_storage" {
  type    = number
  default = 20
}

variable "container_image" {
  type    = string
  default = "nginx:latest"
}

variable "desired_count" {
  type    = number
  default = 0 # kept stopped intentionally for cost, same pattern as RDS; bump to 2 for a live demo
}
