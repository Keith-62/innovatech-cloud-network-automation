variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "web_sg_id" {
  type = string
}

variable "container_image" {
  description = "Nginx container image to run. Placeholder for now, will point at our own image in Amazon ECR once the app content exists."
  type        = string
  default     = "nginx:latest"
}

variable "desired_count" {
  description = "Baseline number of web containers to run when traffic is normal."
  type        = number
  default     = 2
}
