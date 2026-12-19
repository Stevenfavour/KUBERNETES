{{/* Service name. The release name is the service name (helm upgrade --install customers-service ...). */}}
{{- define "petclinic-service.fullname" -}}
{{- default .Release.Name .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "petclinic-service.name" -}}
{{- default .Release.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "petclinic-service.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Selector labels. Deliberately only `app: <service>`: this is what the existing plain manifests,
the Services and the Prometheus ServiceMonitors already use. A Deployment selector is immutable,
so changing it would break taking over the running Deployments.
*/}}
{{- define "petclinic-service.selectorLabels" -}}
app: {{ include "petclinic-service.fullname" . }}
{{- end }}

{{- define "petclinic-service.labels" -}}
{{ include "petclinic-service.selectorLabels" . }}
helm.sh/chart: {{ include "petclinic-service.chart" . }}
app.kubernetes.io/name: {{ include "petclinic-service.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Values.image.tag | toString | trunc 63 | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: petclinic
{{- end }}

{{- define "petclinic-service.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "petclinic-service.fullname" .) .Values.serviceAccount.name }}
{{- else -}}
{{- default "default" .Values.serviceAccount.name }}
{{- end -}}
{{- end }}

{{/* Container port; falls back to the Service port. */}}
{{- define "petclinic-service.containerPort" -}}
{{- default .Values.service.port .Values.containerPort }}
{{- end }}

{{/*
Per-environment settings for replicas, HPA and PDB.
Per-service values files hold them under `environments.<env>`; the env file (dev.yaml / prod.yaml)
only sets `environment: <env>`. That keeps prod settings per service instead of blanket defaults.
*/}}
{{- define "petclinic-service.envValues" -}}
{{- $override := dict -}}
{{- if and .Values.environment .Values.environments (hasKey .Values.environments .Values.environment) -}}
{{- $override = get .Values.environments .Values.environment -}}
{{- end -}}
{{- $base := dict "replicaCount" .Values.replicaCount "autoscaling" .Values.autoscaling "podDisruptionBudget" .Values.podDisruptionBudget -}}
{{- mergeOverwrite (deepCopy $base) (deepCopy $override) | toYaml -}}
{{- end }}
