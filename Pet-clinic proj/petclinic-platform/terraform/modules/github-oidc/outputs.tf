output "role_arn" {
  description = "Role ARN. Store as the AWS_ROLE_ARN secret in the application repo."
  value       = aws_iam_role.github_actions.arn
}

output "role_name" {
  description = "IAM role name."
  value       = aws_iam_role.github_actions.name
}

output "oidc_provider_arn" {
  description = "GitHub OIDC provider ARN."
  value       = local.oidc_provider_arn
}

output "trusted_subject" {
  description = "The only token subject allowed to assume the role."
  value       = local.oidc_subject
}

output "ecr_repository_arns" {
  description = "ECR repositories the role can push to."
  value       = local.repository_arns
}

output "aws_account_id" {
  description = "Store as the AWS_ACCOUNT_ID secret in the application repo."
  value       = data.aws_caller_identity.current.account_id
}
