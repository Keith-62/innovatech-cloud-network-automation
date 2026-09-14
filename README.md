# Terraform: Innovatech Week 1 infrastructure

This is the initial IaC structure for Phase 1.2. It is organized into three modules, matching the three main pieces of the Week 1 architecture from the design document.

## Structure

```
terraform/
  main.tf              root module, wires the three modules together
  variables.tf          root-level input variables
  outputs.tf             root-level outputs (ALB address, DB endpoint)
  providers.tf            AWS provider and Terraform version requirements
  terraform.tfvars.example  copy to terraform.tfvars and fill in real values (not committed)
  modules/
    network/    VPC, public and private subnets, internet gateway, route table, security groups
    compute/    Application Load Balancer, ECS cluster (task definition, ECS service, and auto scaling are still TODO)
    database/   MySQL on Amazon RDS, private subnets only, no public access
```

## Status

The network and database modules are filled in. The compute module has the load balancer and the ECS cluster, but the actual task definition, ECS service, and auto scaling policy are left as TODO comments since they depend on details I have not finalized yet (the container image in ECR, IAM roles, log group setup). Those get filled in during Phase 2, along with actually running `terraform plan` and `terraform apply` against a real AWS account. None of this has been applied yet, this is the initial structure only.

## How to use this later

1. Copy `terraform.tfvars.example` to `terraform.tfvars` and fill in real values, especially `db_password`.
2. Run `terraform init` to download the AWS provider.
3. Run `terraform plan` to see what would be created.
4. Run `terraform apply` once the plan looks right.

## Why Terraform

Picked over Ansible and Pulumi. Reasoning is written up in the Phase 1.2 document, short version: everything here is a managed AWS resource (VPC, ECS Fargate, RDS) rather than a server I am logging into and configuring by hand, which is exactly what Terraform is built for, and it has the most documentation of the three options, which matters since this is my first time doing this.
