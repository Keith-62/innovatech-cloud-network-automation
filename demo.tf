resource "aws_ecr_repository" "demo" {
  name         = "innovatech-demo-app"
  force_delete = true
}

output "demo_ecr_repository_url" {
  value = aws_ecr_repository.demo.repository_url
}
resource "aws_ecs_task_definition" "demo" {
  family                   = "innovatech-demo"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_execution.arn

  container_definitions = jsonencode([
    {
      name      = "demo-app"
      image     = "${aws_ecr_repository.demo.repository_url}:latest"
      essential = true
      portMappings = [
        {
          containerPort = 80
          protocol      = "tcp"
        }
      ]
      environment = [
        { name = "DB_HOST", value = aws_db_instance.main.address },
        { name = "DB_USER", value = var.db_username },
        { name = "DB_PASS", value = var.db_password }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.web.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "demo"
        }
      }
    }
  ])
}

output "demo_public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "demo_web_security_group_id" {
  value = aws_security_group.web.id
}
