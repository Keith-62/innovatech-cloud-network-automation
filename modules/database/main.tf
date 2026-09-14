# Database module
#
# Covers the "database only reachable by the web servers" part of
# the assignment and REQ-NCA-P1-02. This is a MySQL database on
# Amazon RDS, placed in the private subnets from the network module,
# using the db security group that only allows inbound traffic from
# the web tier.

resource "aws_db_subnet_group" "main" {
  name       = "${var.project_name}-${var.environment}-db-subnet-group"
  subnet_ids = var.private_subnet_ids

  tags = {
    Name = "${var.project_name}-${var.environment}-db-subnet-group"
  }
}

resource "aws_db_instance" "main" {
  identifier     = "${var.project_name}-${var.environment}-mysql"
  engine         = "mysql"
  engine_version = "8.0"
  instance_class = var.db_instance_class

  allocated_storage = var.db_allocated_storage

  db_subnet_group_name  = aws_db_subnet_group.main.name
  vpc_security_group_ids = [var.db_sg_id]

  username = var.db_username
  password = var.db_password

  # This is the actual line that satisfies "not exposed to the
  # public internet" from REQ-NCA-P1-02: no public IP for the
  # database, only reachable from inside the VPC through the
  # security group rule.
  publicly_accessible = false

  skip_final_snapshot = true # fine for a dev/coursework environment, would turn this off for real production data

  tags = {
    Name = "${var.project_name}-${var.environment}-mysql"
  }
}
