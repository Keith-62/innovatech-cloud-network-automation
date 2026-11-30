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

variable "guacamole_admin_user" {
  type    = string
  default = "guacadmin"
}

variable "guacamole_admin_password" {
  type      = string
  sensitive = true
  # Guacamole's own vendor-shipped default admin login is guacadmin/guacadmin,
  # created by the DB-seeding Job in k8s/guacamole.yaml. Defaulting this
  # variable to match it means the Lambda integration works out of the box;
  # it is a known, documented gap (rotate this immediately once the demo
  # is done), not an oversight - there was no time in this MVP window to also
  # script a first-boot password rotation.
  default = "guacadmin"
}

variable "guacamole_vnc_password" {
  type      = string
  sensitive = true
  default   = "demo-vnc-2026" # shared demo credential for all 3 desktop pods - documented MVP simplification
}
