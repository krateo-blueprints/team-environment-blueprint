---
type: Architecture
title: team-environment overview
description: What the team-environment chart renders, why a composition can own the namespace, and how each rule the blueprint is reviewed against is met.
resource: team-environment
tags:
  - krateo
  - blueprint
  - namespace
  - rbac
timestamp: 2026-12-14T00:00:00+00:00
---
# Overview

## What is rendered

| object | name | when |
|---|---|---|
| Namespace | `spec.namespace` | always; carries the Pod Security `enforce` label |
| ResourceQuota | `team-environment` | always |
| LimitRange | `team-environment` | always; type Container |
| Role and RoleBinding | `team-environment-admin` | when `groups.admins` is not empty |
| Role and RoleBinding | `team-environment-editor` | when `groups.editors` is not empty |
| Role and RoleBinding | `team-environment-viewer` | when `groups.viewers` is not empty |
| NetworkPolicy | `default-deny` | always: all ingress and egress denied |
| NetworkPolicy | `allow-same-namespace` | `networkPolicy.allowSameNamespace` |
| NetworkPolicy | `allow-dns-egress` | `networkPolicy.allowDnsEgress` |
| NetworkPolicy | `allow-ingress-from-namespaces` | `networkPolicy.ingressFromNamespaces` is not empty |

Everything but the Namespace lives in the Namespace. Nothing is created anywhere else.

## A composition can own the Namespace

Measured on a kind cluster (Kubernetes 1.36) with core-provider 2.13.175, installed from its documented
standalone charts. The composition creates the Namespace as a child (it appears in `status.managed` with an empty
namespace and a cluster path), the chart's namespaced objects are created in it, the composition reaches
`Ready=True`, and deleting the composition deletes the Namespace and everything in it. The install test
(`hack/install-test.sh`, run by the `install-test` workflow) repeats this on every pull request. So the namespace
is not a prerequisite: the blueprint creates it, and refuses to adopt one that already exists (Helm refuses to
take over an object it did not create).

core-provider also writes one namespaced Role and RoleBinding into the new namespace for its own controller
(`<release>-krateo-rbac`). They are core-provider's, not the chart's, and go with the namespace.

## How each rule is met

1. **Nothing in `krateo-system` or the platform's tenancy namespaces.** The chart's objects are all in the
   namespace you name. The name is refused at three layers: the generated CRD (a CEL rule), the template (for a
   plain `helm install`) and `hack/check-render.sh` in CI. The platform's own tenancy charts are not copied or
   targeted; no name here overlaps theirs (`team-environment-*` Roles, a `team-environment` quota).
2. **No ClusterRole, no ClusterRoleBinding.** The three Roles are written out separately (the rule sets are shared
   as template text, not as an object), and every RoleBinding names a Role of the same namespace and binds Groups.
   The admin level can manage Roles and RoleBindings in the namespace; Kubernetes' escalation check still refuses a
   Role that grants more than the admin holds.
3. **The quota subdivides, it never extends** where something already bounds the whole cluster (a child platform's
   host quota, or a cluster owner's limits). It is one ceiling for this namespace and draws on no other quota. See the README. No level can change the quota, the limit range or
   a network policy: all three can read them, and none can write them.
4. **The wording.** "Team environment", everywhere a person reads it.

## What a group can do

- **admins**: everything an editor can, plus service accounts, Roles and RoleBindings of the namespace.
- **editors**: workloads, services, config, secrets, storage and ingresses; exec, attach and port-forward; read the
  namespace's events and limits.
- **viewers**: read workloads, services, config, storage, events and logs. No secrets, no exec.

Groups named `system:` are refused: they belong to the cluster.
