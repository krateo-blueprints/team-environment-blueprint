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
An environment is a namespace this release creates. One that already exists is accepted only when it carries this
release's own Helm marks (an upgrade, or the next reconciliation); any other is refused, whether another release manages
it or nothing does. A render that cannot see the cluster (helm template) finds nothing and passes. It is a check at
render time; hack/namespace-owner-test.sh creates pairs of environments at the same moment, and one of each pair is
installed while the other is refused.
*/}}
{{- define "team-environment.namespaceOwner" -}}
{{- $found := lookup "v1" "Namespace" "" (include "team-environment.namespace" .) -}}
{{- if $found -}}
{{- $marks := (($found.metadata | default dict).annotations) | default dict -}}
{{- if or (ne (index $marks "meta.helm.sh/release-name" | default "") .Release.Name) (ne (index $marks "meta.helm.sh/release-namespace" | default "") .Release.Namespace) -}}
{{- fail "the namespace already exists and this release does not manage it: choose another name" -}}
{{- end -}}
{{- end -}}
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
