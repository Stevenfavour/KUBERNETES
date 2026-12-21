# Runs offline: fake credentials, no API calls. The policy documents are the real provider's output.
provider "aws" {
  region                      = "eu-central-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

override_data {
  target = data.aws_caller_identity.current
  values = {
    account_id = "802589443989"
  }
}

override_data {
  target = data.aws_iam_openid_connect_provider.github[0]
  values = {
    arn = "arn:aws:iam::802589443989:oidc-provider/token.actions.githubusercontent.com"
  }
}

variables {
  github_username      = "octo-user"
  create_oidc_provider = false
}

run "trust_policy_is_app_repo_main_only" {
  command = plan

  assert {
    condition     = output.trusted_subject == "repo:octo-user/spring-petclinic-microservices:ref:refs/heads/main"
    error_message = "trust subject must be the app repo on main"
  }
  assert {
    condition = (
      jsondecode(data.aws_iam_policy_document.trust.json).Statement[0].Action == "sts:AssumeRoleWithWebIdentity" &&
      jsondecode(data.aws_iam_policy_document.trust.json).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:octo-user/spring-petclinic-microservices:ref:refs/heads/main" &&
      jsondecode(data.aws_iam_policy_document.trust.json).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    )
    error_message = "trust policy must use AssumeRoleWithWebIdentity with exact sub and aud"
  }
  assert {
    condition     = !strcontains(data.aws_iam_policy_document.trust.json, "*") && !strcontains(data.aws_iam_policy_document.trust.json, "StringLike")
    error_message = "trust policy must not contain wildcards or StringLike"
  }
}

run "permissions_are_ecr_push_only" {
  command = plan

  assert {
    condition     = !strcontains(data.aws_iam_policy_document.ecr_push.json, "ecr:*") && !strcontains(data.aws_iam_policy_document.ecr_push.json, "\"Action\": \"*\"")
    error_message = "no ecr:* and no * action"
  }
  assert {
    condition = (
      toset(flatten([for s in jsondecode(data.aws_iam_policy_document.ecr_push.json).Statement : s.Action])) ==
      toset(["ecr:GetAuthorizationToken", "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage"])
    )
    error_message = "actions must be exactly the ECR push set"
  }
  assert {
    condition = (
      [for s in jsondecode(data.aws_iam_policy_document.ecr_push.json).Statement : s if s.Resource == "*"][0].Action == "ecr:GetAuthorizationToken" &&
      length([for s in jsondecode(data.aws_iam_policy_document.ecr_push.json).Statement : s if s.Resource == "*"]) == 1
    )
    error_message = "only GetAuthorizationToken may use Resource *"
  }
  assert {
    condition     = length(output.ecr_repository_arns) == 8 && alltrue([for a in output.ecr_repository_arns : startswith(a, "arn:aws:ecr:eu-central-1:802589443989:repository/petclinic-dev-")])
    error_message = "push actions must be scoped to the 8 petclinic repositories"
  }
}

run "provider_is_created_by_default" {
  command = plan
  variables {
    create_oidc_provider = true
  }
  assert {
    condition     = length(aws_iam_openid_connect_provider.github) == 1 && aws_iam_openid_connect_provider.github[0].url == "https://token.actions.githubusercontent.com" && aws_iam_openid_connect_provider.github[0].client_id_list == toset(["sts.amazonaws.com"])
    error_message = "provider must be created for GitHub with audience sts.amazonaws.com"
  }
}

run "existing_provider_is_not_recreated" {
  command = plan
  assert {
    condition     = length(aws_iam_openid_connect_provider.github) == 0
    error_message = "provider must not be created when create_oidc_provider is false"
  }
}

run "wildcard_username_is_rejected" {
  command = plan
  variables {
    github_username = "*"
  }
  expect_failures = [var.github_username]
}

run "missing_username_is_rejected" {
  command = plan
  variables {
    github_username = ""
  }
  expect_failures = [var.github_username]
}
