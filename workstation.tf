data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_iam_role" "workstation" {
  name = "${var.project_name}-${var.environment}-workstation-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })

  tags = {
    Name = "${var.project_name}-${var.environment}-workstation-role"
  }
}

resource "aws_iam_role_policy_attachment" "workstation_ssm" {
  role       = aws_iam_role.workstation.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "workstation" {
  name = "${var.project_name}-${var.environment}-workstation-profile"
  role = aws_iam_role.workstation.name
}

resource "aws_security_group" "workstation" {
  name        = "${var.project_name}-${var.environment}-workstation-sg"
  description = "Workstation (simulated on-premises) - outbound only, no inbound. Access is via SSM Session Manager, not SSH."
  vpc_id      = aws_vpc.main.id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-workstation-sg"
  }
}

resource "aws_instance" "workstation" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.workstation.id]
  iam_instance_profile        = aws_iam_instance_profile.workstation.name
  associate_public_ip_address = true

  tags = {
    Name = "${var.project_name}-${var.environment}-workstation"
    role = "workstation"
  }
}
