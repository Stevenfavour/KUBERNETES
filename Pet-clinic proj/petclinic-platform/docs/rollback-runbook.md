# Rollback runbook

How to get back to a known-good version when a deploy goes wrong.

The tag in `helm-values/<service>.yaml` (`image.tag`) is the source of truth. Git holds the history of every tag,
so a rollback is a Git change first. Use the options in this order:

| # | Option | Use when | Speed |
|---|---|---|---|
| 1 | Git revert of the tag commit | Normal rollback; keeps Git as the truth | minutes |
| 2 | ArgoCD rollback | Need to go back right now and fix Git afterwards | seconds |
| 3 | `kubectl rollout undo` | Emergency, ArgoCD not working | seconds |

Namespace is `petclinic` in every command below.

---

## 0. Find what went wrong and which tag was good

```bash
# What is running now
kubectl -n petclinic get deploy -o custom-columns=NAME:.metadata.name,IMAGE:.spec.template.spec.containers[0].image

# History of tag changes (newest first)
git log --oneline -- helm-values/

# Previous tag of one service
git log -p -3 --format='%h %s' -- helm-values/customers-service.yaml | grep -E '^[0-9a-f]{7} |^[-+] +tag:'
```

Pods that are `Error`, `CrashLoopBackOff` or `ImagePullBackOff` after a tag update are the usual sign.
`ImagePullBackOff` often means the tag was never pushed to ECR (see "All 8 services" below).

---

## 1. GitOps rollback: revert the tag commit (preferred)

`update-image-tags` writes one commit for each build, e.g. `ci: update image tags to a1b2c3d (...)`.
Reverting it puts the previous tags back.

```bash
git pull
git log --oneline -- helm-values/          # find the bad "ci: update image tags" commit
git revert <commit-sha>                     # creates a new commit with the previous tags
git push
```

- **ArgoCD, dev:** auto-sync picks up the commit and deploys the previous version.
- **ArgoCD, prod:** sync is manual. Open the app in the ArgoCD UI and click Sync, or `argocd app sync <app>`.
- **Without ArgoCD yet (helm deploys):** redeploy the reverted values:
  ```bash
  helm upgrade --install <service> ./helm/petclinic-service -n petclinic \
    -f helm-values/<service>.yaml -f helm-values/<env>.yaml
  ```

Because the workflow updates all 8 services in one commit, `git revert` rolls back all 8.
To roll back **one** service and leave the others, set only its tag and commit:

```bash
SHA=<previous-good-tag> yq -i '.image.tag = strenv(SHA)' helm-values/customers-service.yaml
git add helm-values/customers-service.yaml
git commit -m "fix: roll back customers-service image to ${SHA}"
git push
```

The next build moves it forward again, so fix or revert the bad change in the app repo as well.

---

## 2. ArgoCD rollback (fast, outside Git)

ArgoCD can redeploy a previous sync directly.

```bash
argocd app history <app>                    # list previous syncs (ID, revision, date)

# ArgoCD refuses a rollback while auto-sync is on, so turn it off first
argocd app set <app> --sync-policy none
argocd app rollback <app> <history-id>
```

In the UI: *Application → History and Rollback → pick a previous revision → Rollback*.

Afterwards, **Git and the cluster disagree** until you fix Git:

1. Revert the bad tag commit (option 1) and push.
2. Re-enable auto-sync for dev: `argocd app set <app> --sync-policy automated`.

If you skip step 1, the next sync deploys the bad version again.

---

## 3. Emergency: `kubectl rollout undo`

Use when ArgoCD or Git are unavailable and the service must recover now.

```bash
kubectl -n petclinic rollout history deploy/customers-service
kubectl -n petclinic rollout undo deploy/customers-service                  # previous revision
kubectl -n petclinic rollout undo deploy/customers-service --to-revision=3  # a specific one
kubectl -n petclinic rollout status deploy/customers-service
```

Limits:

- ArgoCD self-heal (if enabled) reverts this back to what Git says. Pause auto-sync first: `argocd app set <app> --sync-policy none`.
- Helm does not know about it. The next `helm upgrade` redeploys whatever the values file says.
- Always follow up with option 1 so Git matches the cluster.

If the service was installed with Helm, `helm rollback` is the equivalent:

```bash
helm history customers-service -n petclinic
helm rollback customers-service <revision> -n petclinic
```

---

## 4. Check recovery

```bash
kubectl -n petclinic rollout status deploy/<service>
kubectl -n petclinic get pods -l app=<service>
kubectl -n petclinic logs deploy/<service> --tail=30
```

Then open the app (api-gateway URL) and confirm the affected page loads. In the ArgoCD UI the app should show
**Synced** and **Healthy**.

---

## 5. Test the rollback (PETPLAT-54 acceptance test)

Do this in dev, not prod.

1. Build an image that fails on purpose (for example, a bad datasource URL) and let the pipeline tag and push it.
2. Wait for the `ci: update image tags` commit and the deploy. The affected pods should go to `Error` or `CrashLoopBackOff`.
3. `git revert` that commit and push.
4. Confirm ArgoCD syncs (or run the helm upgrade) and the pods return to `Running`.
5. Record the date and result at the bottom of this file.

| Date | Tester | Result |
|---|---|---|
| | | |

---

## Notes

- **All 8 services get the new tag on every build.** This is only safe if the build pushes all 8 images with that tag.
  If a build pushes only the changed services, the others will point at a tag that does not exist in ECR and show
  `ImagePullBackOff`. Check with:
  ```bash
  aws ecr describe-images --repository-name petclinic-dev-<service> --image-ids imageTag=<sha> --region eu-central-1
  ```
- **Database data is not part of a rollback.** The dev databases use `emptyDir`; schema changes made by a bad version
  stay in the database. The services recreate their tables on start-up (`ddl-auto: update`).
- **Branch protection on `main`** will block the workflow's push. Allow `github-actions[bot]` to push, or switch the
  workflow to open a pull request.
