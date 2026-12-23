data "aws_caller_identity" "current" {}

locals {
  oidc_url = "https://token.actions.githubusercontent.com"

  # Only the application repo's main branch may assume the role.
  # The build workflow runs in the app repo, so the subject must name the app repo.
  # No wildcards: not the platform repo, not other branches, not pull requests.
    use_ids = var.github_owner_id != null && var.app_repo_id != null
  oidc_subject = (
    local.use_ids
    ? "repo:${var.github_username}@${var.github_owner_id}/${var.app_repo_name}@${var.app_repo_id}:ref:refs/heads/main"
    : "repo:${var.github_username}/${var.app_repo_name}:ref:refs/heads/main"
  )

  repository_names = coalesce(
    var.ecr_repository_names,
    [for s in var.services : "${var.ecr_repository_prefix}-${s}"],
  )

  repository_arns = [
    for name in local.repository_names :
    "arn:aws:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/${name}"
  ]

  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 1 : 0

  url             = local.oidc_url
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = var.oidc_thumbprints

  tags = var.tags
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 0 : 1

  url = local.oidc_url
}

data "aws_iam_policy_document" "trust" {
  statement {
    sid     = "GitHubActionsAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.oidc_subject]
    }
  }
}

resource "aws_iam_role" "github_actions" {
  name                 = var.role_name
  description          = "Assumed by the ${var.app_repo_name} build workflow (main branch) to push images to ECR"
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = 3600
    lifecycle {
    precondition {
      condition     = (var.github_owner_id == null) == (var.app_repo_id == null)
      error_message = "Set github_owner_id and app_repo_id together, or neither."
    }
  }
  tags = var.tags
}

data "aws_iam_policy_document" "ecr_push" {
  # GetAuthorizationToken does not support resource-level permissions, so "*" is the only valid resource.
  statement {
    sid       = "EcrAuthorizationToken"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  # Everything else is limited to the petclinic repositories.
  statement {
    sid    = "EcrPushToPetclinicRepositories"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage",
    ]
    resources = local.repository_arns
  }
}

resource "aws_iam_role_policy" "ecr_push" {
  name   = "ecr-push"
  role   = aws_iam_role.github_actions.id
  policy = data.aws_iam_policy_document.ecr_push.json
}
