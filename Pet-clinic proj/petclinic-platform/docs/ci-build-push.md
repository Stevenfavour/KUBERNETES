# Build and push pipeline

The repository-root `.github/workflows/build-push.yml` runs on pushes to `main`. The application is nested
under `spring-petclinic-microservices/`, so the service filters include that prefix. GitHub does not load
workflow files from a nested `.github/workflows/` directory.

```
push to main
  └─ changes     which of the 8 service folders changed (dorny/paths-filter)
      └─ build   one job per changed service: Maven build (linux/arm64) → Trivy scan → push to ECR
          └─ notify-platform   repository_dispatch "app-image-built" with the SHA and the built services
```

Only changed services are built, scanned and pushed. A push that touches no service folder does nothing.

## One-time setup

| Where | Name | Value |
|---|---|---|
| Secret | `AWS_ROLE_ARN` | `terraform output github_actions_role_arn` (github-oidc module) |
| Secret | `PLATFORM_REPO_TOKEN` | Fine-grained PAT with **Contents: Read and write** on the platform repo |
| Variable (optional) | `PLATFORM_REPO` | `owner/name` of the platform repo. Defaults to this repository. |

No AWS access keys are used. The role can only be assumed from this repo's `main` branch.

The workflow assumes ECR repositories named `petclinic-dev-<service>` (for example `petclinic-dev-customers-service`),
tagged with the 7-character commit SHA. If your repositories use another naming, change `ECR_REPOSITORY_PREFIX` at the top of the workflow
and keep it in step with `ecr_repository_prefix` in the Terraform module and `image.repository` in `helm-values/`.

## Trying it

A push that changes only `.github/` or `docs/` builds nothing. To test, change a file inside one service folder
(for example a comment in `spring-petclinic-microservices/spring-petclinic-vets-service/`) and push to `main`. Expected result:
one matrix job named `Build, scan, push (vets-service)`, an image `petclinic-dev-vets-service:<sha7>` in ECR,
and a `ci: update image tags` commit in the platform repo a minute later.

## Reviewing scan results

Every scanned service gets:

- **Job summary:** open the run, then the matrix job. A table lists each CRITICAL and HIGH finding with the package, installed version and fixed version.
- **Artifact:** `trivy-<service>` (JSON, kept 30 days) at the bottom of the run page.
- **Annotation:** a yellow warning when HIGH findings exist.

CRITICAL findings fail the job before anything is pushed, and the platform repo is not notified.
HIGH findings only warn.

A typical fix is a base image or dependency upgrade. `fixed in: none yet` means no patched version exists.

## Accepting a CVE (allowlist)

Add it to `spring-petclinic-microservices/.trivyignore`, with the reason and an expiry so it returns for review:

```
# Not reachable: we never call the affected parser. Accepted by <name>, PETPLAT-123.
CVE-2026-12345 exp:2027-03-31
```

Accepted CVEs are hidden from the report and from the CRITICAL gate. Review the file when entries expire.

## Notes

- **Tests run** as part of `./mvnw install`. Add `-DskipTests` in the build step if you want faster images and run tests in a separate workflow.
- **ARM64 on x86 runners** goes through QEMU and is slow (expect several minutes per service). A native ARM runner (`ubuntu-24.04-arm`) would avoid QEMU.
- **Only service folders trigger builds.** A change to the root `pom.xml` or `docker/` alone builds nothing. Add those paths to the filters if you want them to rebuild every service.
- **Branch restriction:** pushes to branches other than `main` do not start this workflow.
- **Monorepo paths:** the workflow runs from the repository root; Maven and local composite actions are explicitly pointed into `spring-petclinic-microservices/`.
- **Re-running a workflow** pushes the same tag again. If the ECR repositories have tag immutability on, that push is rejected.
- **Why composite actions and not `.github/workflows/reusable/`:** GitHub only supports reusable workflows directly in `.github/workflows/`, and a reusable workflow runs as its own job, so an "ECR login" workflow would not leave the build job logged in. The shared actions live under `spring-petclinic-microservices/.github/actions/`.
