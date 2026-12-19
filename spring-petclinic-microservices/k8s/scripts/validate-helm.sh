#!/usr/bin/env bash
# Validate the generic Helm chart for all 8 services in dev and prod.
#   1. helm lint
#   2. helm template (service values + env values)
#   3. assert replicas / HPA / PDB against the spec
#   4. kubectl apply --dry-run=client on the rendered output
#
# Usage: scripts/validate-helm.sh [service ...]
# Env:   NAMESPACE (default petclinic)  SKIP_KUBECTL=1 (skip step 4, e.g. no cluster access)
#        RENDER_DIR (default .helm-rendered)

set -u
cd "$(dirname "$0")/.."

CHART=helm/petclinic-service
NAMESPACE=${NAMESPACE:-petclinic}
RENDER_DIR=${RENDER_DIR:-.helm-rendered}
SERVICES=(config-server discovery-server api-gateway customers-service visits-service vets-service genai-service admin-server)
ENVS=(dev prod)
[ $# -gt 0 ] && SERVICES=("$@")

# Expected prod settings from the technical spec: "replicas hpa(min/max or -) pdb(yes/no)"
declare -A PROD_EXPECT=(
  [config-server]="2 - yes"
  [discovery-server]="2 - yes"
  [api-gateway]="2 2/6 yes"
  [customers-service]="2 2/4 yes"
  [visits-service]="2 2/4 yes"
  [vets-service]="2 2/4 yes"
  [genai-service]="1 1/3 no"
  [admin-server]="1 - no"
)

for tool in helm; do
  command -v "$tool" >/dev/null || { echo "ERROR: $tool not found in PATH"; exit 2; }
done
if [ "${SKIP_KUBECTL:-0}" != "1" ] && ! command -v kubectl >/dev/null; then
  echo "ERROR: kubectl not found (set SKIP_KUBECTL=1 to skip the dry-run step)"; exit 2
fi

mkdir -p "$RENDER_DIR"
fail=0; checks=0

report() { # status label detail
  checks=$((checks + 1))
  if [ "$1" = ok ]; then printf '  ok    %s\n' "$2"; else printf '  FAIL  %s  %s\n' "$2" "$3"; fail=$((fail + 1)); fi
}

for svc in "${SERVICES[@]}"; do
  [ -f "helm-values/$svc.yaml" ] || { echo "ERROR: helm-values/$svc.yaml missing"; fail=$((fail + 1)); continue; }
  for env in "${ENVS[@]}"; do
    echo "== $svc ($env)"
    values=(-f "helm-values/$svc.yaml" -f "helm-values/$env.yaml")
    out="$RENDER_DIR/$svc-$env.yaml"

    if lint=$(helm lint "$CHART" "${values[@]}" 2>&1); then report ok "helm lint"; else report fail "helm lint" "$(echo "$lint" | grep -E 'ERROR|\[ERROR\]' | head -3)"; fi

    if err=$(helm template "$svc" "$CHART" -n "$NAMESPACE" "${values[@]}" 2>&1 >"$out"); then
      report ok "helm template -> $out"
    else
      report fail "helm template" "$err"; continue
    fi

    # Resource kinds present
    has() { grep -q "^kind: $1\$" "$out"; }
    for k in Deployment Service ConfigMap ServiceAccount; do
      has "$k" && report ok "renders $k" || report fail "renders $k" "missing"
    done

    # Replicas / HPA / PDB expectations
    if [ "$env" = dev ]; then
      has HorizontalPodAutoscaler && report fail "dev has no HPA" "HPA rendered" || report ok "dev has no HPA"
      has PodDisruptionBudget && report fail "dev has no PDB" "PDB rendered" || report ok "dev has no PDB"
      grep -qE '^  replicas: 1$' "$out" && report ok "dev replicas = 1" || report fail "dev replicas = 1" "not found"
    else
      read -r exp_rep exp_hpa exp_pdb <<<"${PROD_EXPECT[$svc]}"
      if [ "$exp_hpa" = "-" ]; then
        has HorizontalPodAutoscaler && report fail "prod has no HPA" "HPA rendered" || report ok "prod has no HPA"
        grep -qE "^  replicas: $exp_rep\$" "$out" && report ok "prod replicas = $exp_rep" || report fail "prod replicas = $exp_rep" "not found"
      else
        min=${exp_hpa%/*}; max=${exp_hpa#*/}
        if has HorizontalPodAutoscaler && grep -qE "^  minReplicas: $min\$" "$out" && grep -qE "^  maxReplicas: $max\$" "$out" && grep -qE '^          averageUtilization: 70$' "$out"; then
          report ok "prod HPA $min-$max @70% CPU"
        else
          report fail "prod HPA $min-$max @70% CPU" "not rendered as expected"
        fi
        grep -qE '^  replicas:' "$out" && report fail "HPA owns replicas" "Deployment also sets replicas" || report ok "HPA owns replicas"
      fi
      if [ "$exp_pdb" = yes ]; then
        has PodDisruptionBudget && grep -qE '^  minAvailable: 1$' "$out" && report ok "prod PDB minAvailable 1" || report fail "prod PDB minAvailable 1" "not rendered"
      else
        has PodDisruptionBudget && report fail "prod has no PDB" "PDB rendered" || report ok "prod has no PDB"
      fi
    fi

    # Secret references must be the existing secret (DB services only)
    if grep -q 'secretKeyRef' "$out"; then
      bad=$(grep -A1 'secretKeyRef:' "$out" | grep 'name:' | grep -v 'petclinic-db-secret' || true)
      [ -z "$bad" ] && report ok "secrets reference petclinic-db-secret" || report fail "secrets reference petclinic-db-secret" "$bad"
    fi

    # kubectl client dry-run
    if [ "${SKIP_KUBECTL:-0}" != "1" ]; then
      if err=$(kubectl apply --dry-run=client -f "$out" 2>&1 >/dev/null); then report ok "kubectl apply --dry-run=client"; else report fail "kubectl apply --dry-run=client" "$err"; fi
    fi
  done
done

echo
if [ "$fail" -eq 0 ]; then echo "PASS: $checks checks across ${#SERVICES[@]} service(s) x ${#ENVS[@]} env(s)"; exit 0
else echo "FAIL: $fail of $checks checks failed"; exit 1; fi
