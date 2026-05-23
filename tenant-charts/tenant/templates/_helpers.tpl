{{/* Common labels stamped on every rendered resource. */}}
{{- define "tenant.labels" -}}
app.kubernetes.io/managed-by: argocd
app.kubernetes.io/part-of: mtkp-platform
platform.mtkp/tenant: {{ .Values.tenant.name | quote }}
platform.mtkp/cluster: {{ .Values.cluster.name | quote }}
platform.mtkp/environment: {{ .Values.cluster.environment | quote }}
{{- with .Values.tenant.labels }}
{{ toYaml . }}
{{- end }}
{{- end -}}

{{/* The namespace the tenant lives in. */}}
{{- define "tenant.namespace" -}}
{{- default .Values.tenant.name .Values.tenant.namespace -}}
{{- end -}}

{{/* The deploy-repo path the tenant Application syncs from. */}}
{{- define "tenant.deployPath" -}}
{{- if .Values.tenant.deployPath -}}
{{- .Values.tenant.deployPath -}}
{{- else -}}
envs/{{ .Values.cluster.environment }}
{{- end -}}
{{- end -}}
