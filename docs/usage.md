---
type: Usage
title: team-environment usage
description: How to install a Team environment, what to check after it is Ready, what each group can do, and what deleting it removes.
resource: team-environment
tags:
  - krateo
  - blueprint
  - namespace
  - rbac
timestamp: 2026-12-14T00:00:00+00:00
---
# Usage

## Requirements

- A cluster you already own, and the Krateo core-provider on it (Kubernetes 1.36 or later, which core-provider needs).
- Your identity provider's group names, as the cluster sees them (the group claim). A Role is bound to a group by
  that string; a group that does not exist grants nothing.
- A network plugin that enforces NetworkPolicy. Without one the policies exist and enforce nothing.

## Install

From the Marketplace, pick Team environment and fill in the form. The one required field is the namespace.
Or apply a `TeamEnvironment`; see [api.md](api.md) and [examples.md](examples.md).

core-provider needs the blueprint's CompositionDefinition. The chart ships it (`compositiondefinition.yaml`); the
installer or whoever registers the blueprint applies it, and grants who may see it (PUBLISHING.md rule 11 of the
organisation's charts repository).

## Check it

```sh
kubectl get teamenvironments.composition.krateo.io -A      # Ready=True
kubectl -n <namespace> get resourcequota,limitrange,role,rolebinding,networkpolicy
kubectl auth can-i create deployments -n <namespace> --as dev --as-group <editors group>   # yes
kubectl auth can-i update resourcequotas -n <namespace> --as dev --as-group <admins group> # no
```

## What it does not do

- It does not give the internet to the pods. Egress is denied except the namespace itself and DNS; add what a
  team needs (a registry mirror, an API) with its own NetworkPolicy, which a cluster admin writes.
- It does not check the sum of a team's quotas against what the team was granted.
- It does not rename: the namespace of an environment cannot change. Delete it and create another.

## Delete

Deleting the `TeamEnvironment` deletes the Namespace, and with it **everything the team created in it**:
workloads, volumes' claims, secrets. Back up what you need first. There is no retain option in this version.
