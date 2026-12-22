{{/*
The namespace, validated once. Every object below lands in it. The schema refuses the same names, but helm
install does not apply the generated CRD's rules, so the chart refuses them too.
*/}}
{{- define "team-environment.namespace" -}}
{{- $ns := required "namespace is required: the name of the team environment" .Values.namespace -}}
{{- if or (hasPrefix "kube-" $ns) (hasPrefix "tenant-" $ns) (eq $ns "krateo-system") (eq $ns "default") -}}
{{- fail "namespace is reserved by the platform and cannot be used for a team environment: it must not start with kube- or tenant-, and must not be krateo-system or default" -}}
{{- end -}}
{{- $ns -}}
{{- end -}}

{{/*
Labels on every object.
*/}}
{{- define "team-environment.labels" -}}
app.kubernetes.io/name: team-environment
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/*
A group list, validated, as RoleBinding subjects. Groups named system: belong to the cluster.
*/}}
{{- define "team-environment.subjects" -}}
{{- range . }}
{{- if hasPrefix "system:" . }}
{{- fail "a group must not start with system:, it is reserved by the cluster" }}
{{- end }}
- kind: Group
  apiGroup: rbac.authorization.k8s.io
  name: {{ . | quote }}
{{- end }}
{{- end -}}
