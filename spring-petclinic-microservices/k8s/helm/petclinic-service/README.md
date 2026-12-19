# petclinic-service Helm chart

One generic chart for all 8 Petclinic services. A service is a release whose **release name is the service name**.

```
helm/petclinic-service/        chart (templates: deployment, service, configmap, serviceaccount, hpa, pdb)
helm-values/<service>.yaml     per-service: image, port, config, env/secret refs, wait-for, prod replicas/HPA/PDB
helm-values/dev.yaml           environment: dev   (1 replica, no HPA, no PDB)
helm-values/prod.yaml          environment: prod  (larger resources)
scripts/validate-helm.sh       lint + render + assertions + kubectl dry-run, all services, dev and prod
```

## Deploy

Later `-f` files win, so the environment file goes last:

```bash
helm upgrade --install customers-service helm/petclinic-service/ \
  -n petclinic \
  -f helm-values/customers-service.yaml \
  -f helm-values/dev.yaml \
  --set image.tag=<sha>
```

Preview without deploying: replace `upgrade --install` with `template`.

## How values are layered

1. `helm/petclinic-service/values.yaml`: defaults for every service.
2. `helm-values/<service>.yaml`: what makes the service different.
3. `helm-values/<env>.yaml`: sets `environment: dev|prod` plus environment-wide settings (resources).

Replicas, HPA and PDB are **per service and per environment**. They live in the service file under
`environments.<env>`; the chart picks the block named by `environment:`. This is how genai-service gets an HPA
but no PDB in prod, and admin-server gets neither. Without an `environments.<env>` block the chart defaults apply
(1 replica, no HPA, no PDB).

HPA and PDB are only rendered when `enabled: true`. When the HPA is enabled the Deployment omits `replicas`.

## Environment variables

- `config:` is a map of non-secret variables, rendered into a ConfigMap and loaded with `envFrom`.
  The pod restarts when it changes (checksum annotation).
- `env:` is a raw list for secret references and anything using `$(VAR)` expansion
  (for example `SPRING_DATASOURCE_URL`). Order matters: a variable can only reference ones defined above it.
- `waitFor:` generates init containers that wait for `host:port` before the app starts.

## Add a new service

1. Copy the closest `helm-values/<service>.yaml`, change image, port, config, env, waitFor.
2. Add an `environments.prod` block if it needs more than one replica, an HPA or a PDB.
3. Add the service to `SERVICES` and `PROD_EXPECT` in `scripts/validate-helm.sh`.
4. Run `scripts/validate-helm.sh <service>`.

## Moving the running Deployments to Helm

Helm refuses to adopt objects it did not create. For each service, delete the old objects (or add the Helm
ownership labels and annotations) before the first `helm upgrade --install`. Selectors are kept as
`app: <service>`, so Services, ServiceMonitors and the `prometheus=enabled` labelling keep working.

## Validate

```bash
scripts/validate-helm.sh                 # all services, dev + prod
scripts/validate-helm.sh api-gateway     # one service
SKIP_KUBECTL=1 scripts/validate-helm.sh  # no cluster access: skips kubectl dry-run
```

Rendered output goes to `.helm-rendered/` (add it to `.gitignore`).
