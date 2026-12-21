# github-oidc

Lets the **application repo's** build workflow push images to ECR without long-lived AWS keys.
GitHub issues the workflow a short-lived OIDC token; AWS exchanges it for temporary credentials
with `sts:AssumeRoleWithWebIdentity`.

What it creates:

| Resource | Detail |
|---|---|
| OIDC provider | `token.actions.githubusercontent.com`, audience `sts.amazonaws.com` (skipped if `create_oidc_provider = false`) |
| IAM role | `petclinic-github-actions-role` |
| Trust policy | action `sts:AssumeRoleWithWebIdentity`; `sub` = `repo:<username>/spring-petclinic-microservices:ref:refs/heads/main` |
| Permissions | `ecr:GetAuthorizationToken` (account-wide, the API has no resource scope) plus `ecr:BatchCheckLayerAvailability`, `InitiateLayerUpload`, `UploadLayerPart`, `CompleteLayerUpload`, `PutImage` on the 8 petclinic repos only |

There is no `ecr:*`, no `*` action, no S3 and no DynamoDB.

## Use

Take the username from the app repo's remote instead of typing it:

```bash
GITHUB_USERNAME=$(git -C ../spring-petclinic-microservices remote get-url origin \
  | sed -E 's#^(git@github\.com:|https://github\.com/)([^/]+)/.*#\2#')
echo "$GITHUB_USERNAME"      # check it before applying
```

Call the module from your environment configuration:

```hcl
variable "github_username" { type = string }

module "github_oidc" {
  source          = "../../modules/github-oidc"
  github_username = var.github_username
  # create_oidc_provider = false   # if the provider already exists in the account
}

output "github_actions_role_arn" { value = module.github_oidc.role_arn }
```

```bash
terraform init
terraform plan  -var "github_username=${GITHUB_USERNAME}"
terraform apply -var "github_username=${GITHUB_USERNAME}"
```

Check whether the provider already exists first. An account can hold only one:

```bash
aws iam list-open-id-connect-providers
```

If `token.actions.githubusercontent.com` is listed, set `create_oidc_provider = false`.

## GitHub secrets (application repo)

| Secret | Value |
|---|---|
| `AWS_REGION` | `eu-central-1` |
| `AWS_ROLE_ARN` | `terraform output github_actions_role_arn` |
| `AWS_ACCOUNT_ID` | `terraform output aws_account_id` |

The build workflow also needs a token that may call `repository_dispatch` on the platform repo
(a fine-grained token with *Contents: Read and write* on that repo), stored as `PLATFORM_REPO_TOKEN`.

## App repo build workflow: the two steps that use this

```yaml
permissions:
  id-token: write      # required for OIDC
  contents: read

steps:
  - uses: aws-actions/configure-aws-credentials@v4
    with:
      role-to-assume: ${{ secrets.AWS_ROLE_ARN }}
      aws-region: ${{ secrets.AWS_REGION }}

  # ... build and push images tagged with the short SHA ...

  - name: Tell the platform repo a new image exists
    env:
      GH_TOKEN: ${{ secrets.PLATFORM_REPO_TOKEN }}
    run: |
      gh api repos/<owner>/<platform-repo>/dispatches \
        -f event_type=app-image-built \
        -f "client_payload[sha]=${GITHUB_SHA::7}"
```

## Verify

```bash
aws iam get-role --role-name petclinic-github-actions-role --query 'Role.AssumeRolePolicyDocument'
```

The `sub` condition must show your username and `spring-petclinic-microservices`, with `refs/heads/main` and no `*`.
A run from any other branch, fork or repo fails with `Not authorized to perform sts:AssumeRoleWithWebIdentity`.

## Tests

`tests/oidc.tftest.hcl` runs offline with fake credentials and checks the generated policies:
exact `sub` and `aud`, `AssumeRoleWithWebIdentity` only, no wildcards, no `ecr:*`, only
`GetAuthorizationToken` on `Resource: *`, and push actions limited to the 8 repositories.

```bash
terraform init -backend=false
terraform test
```
