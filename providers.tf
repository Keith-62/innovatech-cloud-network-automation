terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Remote state backend. Not filled in yet, using local state for now
  # while I'm still building the structure. I will move this to an S3
  # backend before actually running this against real AWS, so state
  # isn't just sitting on my own laptop.
  # backend "s3" {
  #   bucket = "innovatech-terraform-state"
  #   key    = "week1/terraform.tfstate"
  #   region = "eu-central-1"
  # }
}

provider "aws" {
  region = var.aws_region
}
