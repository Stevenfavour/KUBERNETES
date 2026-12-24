provider "aws" {
  region = "eu-central-1"

  default_tags {
    tags = {
      Project     = "petclinic"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

module "vpc" {
  source              = "../../modules/vpc"
  project             = "petclinic"
  environment         = var.environment
  vpc_cidr            = "10.0.0.0/16"
  public_subnet_cidrs = ["10.0.1.0/24", "10.0.2.0/24"]
  availability_zones  = ["eu-central-1a", "eu-central-1b"]
  # tags omitted to inherit default tags
}

module "eks" {
  source            = "../../modules/eks"
  environment       = var.environment
  vpc_id            = module.vpc.vpc_id
  public_subnet_ids = module.vpc.public_subnet_ids
  # optional overrides
}
module "ecr" {
  source              = "../../modules/ecr"
  for_each            = toset(var.services)
  repository_name    = "petclinic-${var.environment}-${each.key}"
  environment        = var.environment
  image_tag_mutability = "IMMUTABLE"
  # using default lifecycle policy defined in module
}

module "github_oidc" {
  source = "../../modules/github-oidc"
  app_repo_name   = "KUBERNETES"
  github_owner_id = "43701907"
  app_repo_id     = "1503597359"
  # Defaults you can leave out: app_repo_name, role_name, aws_region, ecr_repository_prefix, services
  # create_oidc_provider = false   # set this if token.actions.githubusercontent.com already exists in the account

  tags = {
    Project   = "petclinic"
    ManagedBy = "terraform"
  }
}