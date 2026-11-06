resource "aws_iam_role" "ssm_maintenance_window" {
  name = "${var.project_name}-${var.environment}-ssm-maintenance-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "ssm.amazonaws.com" }
    }]
  })

  tags = {
    Name = "${var.project_name}-${var.environment}-ssm-maintenance-role"
  }
}

resource "aws_iam_role_policy_attachment" "ssm_maintenance_window" {
  role       = aws_iam_role.ssm_maintenance_window.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonSSMMaintenanceWindowRole"
}

resource "aws_ssm_maintenance_window" "patching" {
  name     = "${var.project_name}-${var.environment}-workstation-patching"
  schedule = "cron(0 3 ? * SUN *)"
  duration = 2
  cutoff   = 1

  tags = {
    Name = "${var.project_name}-${var.environment}-workstation-patching"
  }
}

resource "aws_ssm_maintenance_window_target" "workstation" {
  window_id     = aws_ssm_maintenance_window.patching.id
  resource_type = "INSTANCE"

  targets {
    key    = "tag:role"
    values = ["workstation"]
  }
}

resource "aws_ssm_maintenance_window_task" "patch_workstation" {
  window_id        = aws_ssm_maintenance_window.patching.id
  task_type        = "RUN_COMMAND"
  task_arn         = "AWS-RunPatchBaseline"
  priority         = 1
  service_role_arn = aws_iam_role.ssm_maintenance_window.arn
  max_concurrency  = "1"
  max_errors       = "1"

  targets {
    key    = "WindowTargetIds"
    values = [aws_ssm_maintenance_window_target.workstation.id]
  }

  task_invocation_parameters {
    run_command_parameters {
      parameter {
        name   = "Operation"
        values = ["Install"]
      }
    }
  }
}
