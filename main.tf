# Root module. This wires the three building blocks of the Week 1
# architecture together: network, compute, and database. Each one is
# its own module under modules/ so it can be worked on separately.
#
# This is the initial structure for Phase 1.2. The modules themselves
# are still mostly placeholders (see the TODO comments inside each
# one) and get filled in and tested against real AWS during Phase 2.

module "network" {
  source = "./modules/network"

  project_name = var.project_name
  environment  = var.environment
}

module "compute" {
  source = "./modules/compute"

  project_name      = var.project_name
  environment       = var.environment
  vpc_id            = module.network.vpc_id
  public_subnet_ids = module.network.public_subnet_ids
  web_sg_id         = module.network.web_sg_id
}

module "database" {
  source = "./modules/database"

  project_name       = var.project_name
  environment        = var.environment
  private_subnet_ids = module.network.private_subnet_ids
  db_sg_id           = module.network.db_sg_id
  db_username        = var.db_username
  db_password        = var.db_password
}
