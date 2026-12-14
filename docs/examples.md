---
type: ExampleIndex
title: team-environment examples
description: The examples of the team-environment blueprint.
resource: team-environment
tags:
  - krateo
  - blueprint
  - namespace
  - rbac
timestamp: 2026-12-14T00:00:00+00:00
---
# Examples

| example | what it shows |
|---|---|
| [examples/basic](../examples/basic) | an environment for one team: three groups, a gateway namespace, a tighter quota |

The fixtures the lint and the install test render are `helm/team-environment/ci/*-values.yaml`: the namespace alone,
and every input set.
