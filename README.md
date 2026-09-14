# Terraform: Innovatech Week 1 infrastructure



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



