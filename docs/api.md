---
type: API
title: team-environment API
description: The TeamEnvironment kind core-provider generates from the chart, its served version and the objects it manages.
resource: team-environment
tags:
  - krateo
  - blueprint
  - namespace
  - rbac
timestamp: 2026-12-14T00:00:00+00:00
---
# API

core-provider generates the CRD from `values.schema.json` and serves it as:

| | |
|---|---|
| group | `composition.krateo.io` |
| kind | `TeamEnvironment` (plural `teamenvironments`) |
| version | `v<chart version, dots as dashes>`: chart `0.1.0` is `v0-1-0` |
| scope | namespaced: the composition lives in the namespace where the request is made |

`spec` is the chart's values. Two rules are enforced by the API server, in addition to the schema:

- `spec.namespace` must not be a reserved name, and cannot change once set.
- No entry of `spec.groups.*` may start with `system:`.

`status.managed` lists every child, the Namespace included (its `namespace` is empty and its path is the
cluster-scoped one). `status.managedChildrenCount` is the count; for a render with all three groups, an ingress
namespace and the defaults it is 13.

The CompositionDefinition ships in the chart (`compositiondefinition.yaml`), named `team-environment` in
`krateo-system`: that is where the definition lives, not where a team environment is. The Team environment's
objects are never created there.
