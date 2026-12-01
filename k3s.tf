# Self-managed Kubernetes (k3s on EC2), single node for this MVP
# (REQ-NCA-FlavorB-05). One node is both control plane and worker, which
# matches this project's SOHO scale rather than a multi-node HA setup a
# larger org would need. Calico (not the default Flannel) is installed in
# k3s/bootstrap.sh so REQ-06 NetworkPolicy segmentation is actually enforced.
# Storage for the MySQL pod's PersistentVolumeClaim uses k3s's built-in
# local-path provisioner, which is itself backed by this node's EBS root
# volume - functionally the same "EBS-backed PV" outcome the design doc
# calls for, without a separate EBS CSI driver install that would only start
# to matter once there's more than one node to schedule across.

resource "aws_ecr_repository" "portal_frontend" {
  name         = "${var.project_name}-portal-frontend"
  force_delete = true
}

resource "aws_ecr_repository" "portal_backend" {
  name         = "${var.project_name}-portal-backend"
  force_delete = true
}

resource "aws_ecr_repository" "desktop_engineering" {
  name         = "${var.project_name}-desktop-engineering"
  force_delete = true
}

resource "aws_ecr_repository" "desktop_finance" {
  name         = "${var.project_name}-desktop-finance"
  force_delete = true
}

resource "aws_ecr_repository" "desktop_hr" {
  name         = "${var.project_name}-desktop-hr"
  force_delete = true
}

resource "aws_security_group" "k3s" {
  name        = "${var.project_name}-${var.environment}-k3s-sg"
  description = "k3s node - only the portal NodePort is open to the internet; no SSH, management is via SSM like the workstation."
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "Portal frontend NodePort (HTTP only for this MVP - TLS/ALB is a documented next step, not built yet)"
    from_port   = 30080
    to_port     = 30080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "Guacamole web UI NodePort - this is the only path to the role-based desktop pods; the desktop pods themselves have no ingress rule here at all (Calico NetworkPolicy restricts them to guacd only, see k8s/networkpolicy.yaml)"
    from_port   = 30090
    to_port     = 30090
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-k3s-sg"
  }
}

resource "aws_iam_role" "k3s_node" {
  name = "${var.project_name}-${var.environment}-k3s-node-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })

  tags = {
    Name = "${var.project_name}-${var.environment}-k3s-node-role"
  }
}

resource "aws_iam_role_policy_attachment" "k3s_node_ssm" {
  role       = aws_iam_role.k3s_node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "k3s_node_ecr" {
  name = "${var.project_name}-${var.environment}-k3s-node-ecr"
  role = aws_iam_role.k3s_node.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "EcrAuth"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Sid    = "EcrPull"
        Effect = "Allow"
        Action = [
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
        ]
        Resource = [
          aws_ecr_repository.portal_frontend.arn,
          aws_ecr_repository.portal_backend.arn,
          aws_ecr_repository.desktop_engineering.arn,
          aws_ecr_repository.desktop_finance.arn,
          aws_ecr_repository.desktop_hr.arn,
        ]
      },
    ]
  })
}

resource "aws_iam_instance_profile" "k3s_node" {
  name = "${var.project_name}-${var.environment}-k3s-node-profile"
  role = aws_iam_role.k3s_node.name
}

data "aws_ssm_parameter" "al2023_k3s" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "k3s_node" {
  ami                         = data.aws_ssm_parameter.al2023_k3s.value
  instance_type               = "t3.xlarge"
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.k3s.id]
  iam_instance_profile        = aws_iam_instance_profile.k3s_node.name
  associate_public_ip_address = true
  user_data                   = file("${path.module}/k3s/bootstrap.sh")

  credit_specification {
    cpu_credits = "unlimited"
  }

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-k3s-node"
    role = "k3s-single-node"
  }
}

# CI (running on the self-hosted runner) has no direct network path to the
# k3s API server - port 6443 is intentionally not opened to the internet,
# same "no direct exposure" reasoning as everything else in this design.
# Instead CI uploads rendered manifests here, then tells the node to pull
# and apply them via SSM (aws ssm send-command), which the node already
# has permission for via AmazonSSMManagedInstanceCore.
resource "aws_s3_bucket" "deploy_manifests" {
  bucket        = "${var.project_name}-${var.environment}-deploy-manifests-${data.aws_caller_identity.current.account_id}"
  force_destroy = true

  tags = {
    Name = "${var.project_name}-${var.environment}-deploy-manifests"
  }
}

resource "aws_s3_bucket_public_access_block" "deploy_manifests" {
  bucket                  = aws_s3_bucket.deploy_manifests.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_iam_role_policy" "k3s_node_s3" {
  name = "${var.project_name}-${var.environment}-k3s-node-s3"
  role = aws_iam_role.k3s_node.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid    = "ReadDeployManifests"
      Effect = "Allow"
      Action = ["s3:GetObject", "s3:ListBucket"]
      Resource = [
        aws_s3_bucket.deploy_manifests.arn,
        "${aws_s3_bucket.deploy_manifests.arn}/*",
      ]
    }]
  })
}
