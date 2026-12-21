variable "github_username" {
  description = "GitHub user or org that owns the application repo (spring-petclinic-microservices)"
  type        = string
  default = "Stevenfavour"
}

variable "aws_region" {
  description = "Region of the ECR repositories."
  type        = string
  default     = "eu-central-1"
}

variable "app_repo_name" {
  description = "Application repo whose build workflow assumes the role. Not the platform repo."
  type        = string
  default     = "spring-petclinic-microservices"
}

variable "role_name" {
  description = "Name of the IAM role assumed by GitHub Actions."
  type        = string
  default     = "petclinic-github-actions-role"
}

variable "create_oidc_provider" {
  description = <<-EOT
    Create the GitHub OIDC provider. An AWS account can hold only one provider per URL.
    Set to false if token.actions.githubusercontent.com already exists in the account.
  EOT
  type        = bool
  default     = true
}

variable "oidc_thumbprints" {
  description = "Thumbprints for token.actions.githubusercontent.com. AWS verifies GitHub through its trusted CA library, but the API still expects a list."
  type        = list(string)
  default = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]
}

variable "ecr_repository_prefix" {
  description = "Prefix of the ECR repositories the role may push to. Matches the repos in use, e.g. petclinic-dev-customers-service."
  type        = string
  default     = "petclinic-dev"
}

variable "services" {
  description = "Service names; each maps to the ECR repository <ecr_repository_prefix>-<service>."
  type        = list(string)
  default = [
    "config-server",
    "discovery-server",
    "api-gateway",
    "customers-service",
    "vets-service",
    "visits-service",
    "genai-service",
    "admin-server",
  ]
}

variable "ecr_repository_names" {
  description = "Explicit ECR repository names. Overrides prefix + services when set."
  type        = list(string)
  default     = null
}

variable "tags" {
  description = "Tags applied to the IAM resources."
  type        = map(string)
  default     = {}
}


