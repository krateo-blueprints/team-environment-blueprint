---
type: Component
title: team-environment-blueprint
description: A Krateo blueprint for a team environment inside a cluster you already own: a namespace with a quota, namespaced access for the groups you name, and a default-deny network policy.
resource: team-environment
tags:
  - krateo
  - blueprint
  - namespace
  - rbac
timestamp: 2026-12-14T00:00:00+00:00
---
# team-environment-blueprint

A Team environment is one namespace with a ResourceQuota and a LimitRange, namespaced admin, editor and viewer
access for the groups you name, and a default-deny NetworkPolicy with explicit allows. It is provider-independent:
it needs no cloud and no operator, only a cluster and core-provider.

| | |
|---|---|
| published | `oci://ghcr.io/krateo-blueprints/charts/team-environment` |
| channel | blueprints |
| maturity | alpha |
| generated kind | `TeamEnvironment`, served at `composition.krateo.io/v<chart version, dots as dashes>` |
| created | one Namespace, one ResourceQuota, one LimitRange, up to three Roles and RoleBindings, up to four NetworkPolicies |

## Where to go next

- [overview.md](overview.md): what is rendered, and why it is shaped this way
- [usage.md](usage.md): installing it, what each group can do, deleting it
- [configuration.md](configuration.md): every value
- [api.md](api.md): the generated kind
- [release.md](release.md): releasing and the install test
