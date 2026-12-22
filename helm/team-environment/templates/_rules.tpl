{{/*
The rule sets of the three Roles. Three small Roles are duplicated on purpose instead of shared through a
ClusterRole: nothing this chart creates outside the namespace can be bound to anyone else. No rule uses
apiGroups or verbs of "*", and none grants escalate, bind or impersonate.
*/}}

{{/* Read the quota and the limits that were set for the team: every level can see them, none can change them. */}}
{{- define "team-environment.rules.limits-read" -}}
- apiGroups: [""]
  resources: [resourcequotas, limitranges]
  verbs: [get, list, watch]
- apiGroups: [networking.k8s.io]
  resources: [networkpolicies]
  verbs: [get, list, watch]
{{- end -}}

{{/* Read what runs in the namespace. Secrets are not here. */}}
{{- define "team-environment.rules.read" -}}
- apiGroups: [""]
  resources: [pods, pods/log, services, endpoints, configmaps, persistentvolumeclaims, serviceaccounts, events, replicationcontrollers]
  verbs: [get, list, watch]
- apiGroups: [discovery.k8s.io]
  resources: [endpointslices]
  verbs: [get, list, watch]
- apiGroups: [apps]
  resources: [deployments, statefulsets, daemonsets, replicasets]
  verbs: [get, list, watch]
- apiGroups: [batch]
  resources: [jobs, cronjobs]
  verbs: [get, list, watch]
- apiGroups: [autoscaling]
  resources: [horizontalpodautoscalers]
  verbs: [get, list, watch]
- apiGroups: [networking.k8s.io]
  resources: [ingresses]
  verbs: [get, list, watch]
- apiGroups: [policy]
  resources: [poddisruptionbudgets]
  verbs: [get, list, watch]
{{- end -}}

{{/* Run and change workloads, config, secrets and storage. */}}
{{- define "team-environment.rules.manage" -}}
- apiGroups: [""]
  resources: [services, endpoints, configmaps, secrets, persistentvolumeclaims, replicationcontrollers]
  verbs: [get, list, watch, create, update, patch, delete, deletecollection]
- apiGroups: [""]
  resources: [pods]
  verbs: [get, list, watch, create, update, patch, delete, deletecollection]
- apiGroups: [""]
  resources: [pods/log]
  verbs: [get, list, watch]
- apiGroups: [""]
  resources: [pods/exec, pods/attach, pods/portforward]
  verbs: [get, create]
- apiGroups: [""]
  resources: [events]
  verbs: [get, list, watch]
- apiGroups: [discovery.k8s.io]
  resources: [endpointslices]
  verbs: [get, list, watch]
- apiGroups: [apps]
  resources: [deployments, deployments/scale, statefulsets, statefulsets/scale, daemonsets, replicasets, replicasets/scale]
  verbs: [get, list, watch, create, update, patch, delete, deletecollection]
- apiGroups: [batch]
  resources: [jobs, cronjobs]
  verbs: [get, list, watch, create, update, patch, delete, deletecollection]
- apiGroups: [autoscaling]
  resources: [horizontalpodautoscalers]
  verbs: [get, list, watch, create, update, patch, delete, deletecollection]
- apiGroups: [networking.k8s.io]
  resources: [ingresses]
  verbs: [get, list, watch, create, update, patch, delete, deletecollection]
- apiGroups: [policy]
  resources: [poddisruptionbudgets]
  verbs: [get, list, watch, create, update, patch, delete, deletecollection]
{{- end -}}

{{/* The composition kinds the namespace's groups may use, named in .Values.services: group fixed, no wildcard (the schema
     pattern allows lowercase letters and digits only). Admins and editors manage them, viewers read them. Rendered only
     when the list is not empty, so an empty list changes nothing. */}}
{{- define "team-environment.rules.services-manage" -}}
- apiGroups: [composition.krateo.io]
  resources: {{ . | toJson }}
  verbs: [get, list, watch, create, update, patch, delete, deletecollection]
{{- end -}}

{{- define "team-environment.rules.services-read" -}}
- apiGroups: [composition.krateo.io]
  resources: {{ . | toJson }}
  verbs: [get, list, watch]
{{- end -}}
