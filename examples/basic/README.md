---
type: Example
title: Basic Team environment
description: A Team environment for one team: three groups, an ingress namespace and a tighter quota.
resource: team-environment
tags:
  - krateo
  - blueprint
  - namespace
  - rbac
timestamp: 2026-12-14T00:00:00+00:00
---
# Basic

A `TeamEnvironment` for a payments team. The environment is the namespace `payments-dev`; the request lives in
`team-requests`. Replace the group names with the ones your identity provider emits.

```sh
kubectl create namespace team-requests
kubectl apply -f composition.yaml
kubectl -n team-requests get teamenvironments.composition.krateo.io payments
```

The apiVersion follows the chart version (`v0-1-0` is 0.1.0): set it to the version you installed.

After it is Ready, `payments-dev` holds a quota of 10 pods and 2/4 CPU, a LimitRange, three Roles bound to the three
groups, and four NetworkPolicies: default-deny, same namespace, DNS, and ingress from `gateway-system`.
