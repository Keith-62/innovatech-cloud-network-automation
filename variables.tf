variable "aws_region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "eu-central-1"
}

variable "project_name" {
  description = "Short name used to prefix/tag resources, e.g. innovatech."
  type        = string
  default     = "innovatech"
}

variable "environment" {
  description = "Environment name, e.g. dev or prod."
  type        = string
  default     = "dev"
}

variable "db_username" {
  description = "Master username for the MySQL database."
  type        = string
  default     = "admin"
}

variable "db_password" {
  description = "Master password for the MySQL database. Do not put a real value here, pass it in with a .tfvars file that is not committed, or an environment variable."
  type        = string
  sensitive   = true
}
