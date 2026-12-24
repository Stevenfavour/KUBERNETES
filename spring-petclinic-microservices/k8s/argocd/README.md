# ArgoCD

ArgoCD **v3.6.7** (images pinned inside `install/install.yaml`: argocd v3.6.7, dex v2.46.0, redis 8.10.1-alpine).
`install.yaml` is the unmodified upstream file. The `stable` URL and the `v3.6.7` tag URL return the identical file.
To upgrade, download a newer tag, replace the file, and re-apply:

```bash
curl -sL https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.7/manifests/install.yaml -o k8s/argocd/install/install.yaml
```

## 1. Install

```bash
kubectl apply -f k8s/argocd/install/namespace.yaml
kubectl apply -n argocd --server-side --force-conflicts -f k8s/argocd/install/install.yaml
```

Why not `kubectl apply -n argocd -f k8s/argocd/install/` as the spec says:

- `-n argocd` is required: no namespaced resource in `install.yaml` carries `metadata.namespace`, so without it everything lands in `default`.
- Alphabetical order applies `install.yaml` before `namespace.yaml`, so the first run fails until the namespace exists.
- The `applicationsets.argoproj.io` CRD is 387,270 bytes, above the 262,144-byte annotation limit, so plain client-side apply rejects it. `--server-side` avoids that.

Check it is healthy:

```bash
kubectl -n argocd get pods
kubectl -n argocd rollout status deploy/argocd-server deploy/argocd-repo-server deploy/argocd-redis
kubectl -n argocd rollout status statefulset/argocd-application-controller
```

## 2. Access and admin password

```bash
kubectl port-forward svc/argocd-server -n argocd 8443:443        # UI: https://localhost:8443

argocd admin initial-password -n argocd                           # initial admin password
argocd login localhost:8443 --username admin --insecure
argocd account update-password                                    # change it
kubectl -n argocd delete secret argocd-initial-admin-secret       # remove the initial one after changing
```

## 3. RBAC and the developer account

```bash
kubectl apply --server-side --force-conflicts -f k8s/argocd/argocd-rbac-cm.yaml

kubectl -n argocd patch configmap argocd-cm --type merge -p '{"data":{"accounts.developer":"login"}}'
argocd account update-password --account developer --current-password '<admin password>' --new-password '<developer password>'
```

- **admin:** everything, including prod sync and all settings.
- **developer:** view all applications, sync and read logs for `*-dev` applications only. No prod sync, no create/update/delete.
- Everyone else: no access (`policy.default` is empty).
- SSO (optional, later): configure an OIDC connector in `argocd-cm`, then map groups in `policy.csv` (example lines are in the file).

## 4. Applications

Everything ArgoCD deploys is read from the remote `main` branch, so push the chart and values first.

```bash
scripts/generate-argocd-apps.sh          # derives repoURL and the chart path from `git remote get-url origin`
kubectl apply -f k8s/argocd/applications/dev/
kubectl apply -f k8s/argocd/applications/prod/
```

Private repository: `argocd repo add <repoURL> --username <user> --password <read-only token>`.

Defaults you can override when generating: `DEV_NAMESPACE=petclinic`, `PROD_NAMESPACE=petclinic-prod`, `TARGET_REVISION=main`.

## 5. Before the first sync

- **Dev destination is `petclinic`**, where the services already run. Applications adopt the existing resources. `prune: true` only removes resources ArgoCD itself manages, so the database Deployments and `petclinic-db-secret` are not touched. After dev is synced, drop the old Helm release records so two tools do not own the same objects: `kubectl -n petclinic delete secret -l owner=helm`.
- **Prod needs its own database setup.** `petclinic-db-secret` and the three DB manifests are not part of the chart. Create them in `petclinic-prod` before syncing: `kubectl create namespace petclinic-prod`, then create the secret and apply the DB manifests with `-n petclinic-prod`.
- Image tags come from `helm-values/<service>.yaml` (`image.tag`), written by the update-image-tags workflow.

## 6. Test the GitOps loop

1. Change `image.tag` in `helm-values/vets-service.yaml`, commit and push to `main`.
2. Dev: `argocd app get vets-service-dev --refresh`. It syncs by itself (ArgoCD polls Git about every 3 minutes unless you add a webhook).
3. Prod: `argocd app get vets-service-prod` shows `OutOfSync`. Release with `argocd app sync vets-service-prod`.
4. Rollback: `git revert` the tag commit and push; dev follows automatically, prod needs another manual sync.
5. Record the time from push to running pod: `argocd app history vets-service-dev` and `kubectl -n petclinic get pods -w`. Target for dev: under 10 minutes.
