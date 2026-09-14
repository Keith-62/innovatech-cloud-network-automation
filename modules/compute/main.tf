# Compute module
#
# Covers REQ-NCA-P1-03 (containerized web service) and
# REQ-NCA-P1-04 (scaling for peak usage, cost control off-peak).
#
# The load balancer and ECS cluster are defined below since those
# are stable regardless of what the app looks like. The task
# definition, ECS service, and auto scaling policy are left as
# TODOs, they depend on things I have not finalized yet (the actual
# container image, IAM roles, log group setup), so I would rather
# add them properly in Phase 2 than fill them in with guesses now.

resource "aws_lb" "web" {
  name               = "${var.project_name}-${var.environment}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [var.web_sg_id]
  subnets            = var.public_subnet_ids

  tags = {
    Name = "${var.project_name}-${var.environment}-alb"
  }
}

resource "aws_lb_target_group" "web" {
  name        = "${var.project_name}-${var.environment}-tg"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip" # required for Fargate

  health_check {
    path                = "/"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 30
    timeout             = 5
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

resource "aws_ecs_cluster" "main" {
  name = "${var.project_name}-${var.environment}-cluster"
}

# TODO (Phase 2): aws_ecs_task_definition for the Nginx container
#   - needs an execution role (to pull the image / write logs) and
#     a CloudWatch log group
#   - will reference var.container_image once we have our own image
#     in ECR instead of the placeholder nginx:latest

# TODO (Phase 2): aws_ecs_service
#   - launch_type = "FARGATE"
#   - desired_count = var.desired_count
#   - attaches to aws_lb_target_group.web above
#   - places tasks in var.public_subnet_ids with the web security group

# TODO (Phase 2): aws_appautoscaling_target + aws_appautoscaling_policy
#   - target tracking on ECS service CPU utilization
#   - this is what implements REQ-NCA-P1-04 (scale up for peak,
#     scale down for off-peak) and ties into the CloudWatch alarms
#     from the monitoring design
