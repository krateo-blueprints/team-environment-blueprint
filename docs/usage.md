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

## Where to offer it

Offer it where something already bounds the whole cluster: inside a child platform (the host namespace's quota bounds
everything the child runs) or on a cluster whose owner holds the limits. Do not offer it to users whose limit is a
quota in their own namespace: a namespace created here is outside that quota. On such a platform, register it for
administrators only.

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

## Which blueprints the groups may use

By default the groups can run workloads in the namespace but create no composition, because a Role names the kinds it
allows and none is named. List the blueprints in `services` by the plural resource name of their kind:

```yaml
spec:
  namespace: payments-dev
  groups:
    editors: [payments-devs]
  services: [webapps, databases]
```

Admins and editors may then create, change and delete `webapps` and `databases` (group `composition.krateo.io`) in
this namespace and nowhere else; viewers may read them. Any other composition kind is refused by the API server
(403). Removing a name from the list removes the rule from the same Role; compositions already created stay.

```sh
kubectl auth can-i create webapps.composition.krateo.io -n payments-dev --as dev --as-group payments-devs   # yes
kubectl auth can-i create other.composition.krateo.io  -n payments-dev --as dev --as-group payments-devs   # no
```

The list does not make a blueprint appear or disappear in the Marketplace: that is decided by who may list its
definition. It decides only what can be created in this namespace.

## The sandbox

The blueprint sandbox does not install this chart. It accepts only objects inside its own test namespace and no
NetworkPolicy, and this chart creates a Namespace and its NetworkPolicies. A version of this chart therefore gets no passed
sandbox test, and a platform that asks for one before an approval cannot approve it.

The chart is tested by its own install test (`hack/install-test.sh`), which creates, checks and deletes an environment.
`sandbox-values.yaml` (in the chart) names the one required value, a neutral namespace `team-env-sandbox`, for a render or
an install test without further input.

## What it does not do

- It does not give the internet to the pods. Egress is denied except the namespace itself and DNS; add what a
  team needs (a registry mirror, an API) with its own NetworkPolicy, which a cluster admin writes.
- It does not extend or draw on any other quota. The ResourceQuota covers this namespace only, so it is not a
  share of a quota held elsewhere, and it does not check the sum of a team's environments against anything.
- It does not rename: the namespace of an environment cannot change. Delete it and create another.

## Delete

Deleting the `TeamEnvironment` deletes the Namespace, and with it **everything the team created in it**:
workloads, volumes' claims, secrets. Back up what you need first. There is no retain option in this version.
