---
type: Configuration
title: team-environment configuration
description: Every value of the team-environment chart, its default and its limits, and the names and groups that are refused.
resource: team-environment
tags:
  - krateo
  - blueprint
  - namespace
  - rbac
timestamp: 2026-12-14T00:00:00+00:00
---
# Configuration

The schema (`values.schema.json`) is closed. `namespace` is the one required key and has no default; every other
default is the same in `values.yaml` and in the schema (the organisation's publishing rule 15).

| value | type | default | limits |
|---|---|---|---|
| `namespace` | string | none | DNS label, at most 63 characters; immutable once set |
| `podSecurity` | string | `baseline` | `privileged`, `baseline`, `restricted` |
| `groups.admins`, `.editors`, `.viewers` | list of strings | `[]` | at most 50 each, up to 253 characters; none may start with `system:`. A group is a string exactly as the token carries it, a bare name or a full path (`/acme/dev`); it is a subject only and never part of an object name |
| `services` | list of strings | `[]` | at most 50; each the plural resource name of a composition kind in the fixed group `composition.krateo.io` (for example `webapps`): lowercase letters and digits only, so a wildcard, a slash or a subresource is refused. Not to be confused with `quota.services`, the Service count |
| `quota.pods` | integer | `20` | 0 to 100000 |
| `quota.requestsCpu`, `.limitsCpu` | quantity | `4`, `8` | cores or millicores: `4`, `500m` |
| `quota.requestsMemory`, `.limitsMemory` | quantity | `8Gi`, `16Gi` | `512Mi`, `8Gi`, `1G` |
| `quota.persistentVolumeClaims`, `.services` | integer | `10`, `10` | 0 to 100000 |
| `limitRange.defaultRequestCpu`, `.defaultRequestMemory` | quantity | `100m`, `128Mi` | what a container with no request gets |
| `limitRange.defaultLimitCpu`, `.defaultLimitMemory` | quantity | `500m`, `512Mi` | what a container with no limit gets |
| `networkPolicy.allowSameNamespace` | boolean | `true` | ingress and egress between the namespace's pods |
| `networkPolicy.allowDnsEgress` | boolean | `true` | port 53, UDP and TCP, to pods labelled `k8s-app=kube-dns` |
| `networkPolicy.dnsNamespace` | string | `kube-system` | the namespace of the cluster DNS |
| `networkPolicy.ingressFromNamespaces` | list of strings | `[]` | at most 20; matched by `kubernetes.io/metadata.name` |

## Refused names

`krateo-system`, `default`, any name that starts with `kube-`, and any name that starts with `tenant-` (the
namespaces the platform's own tenancy charts create). The generated CRD refuses them when the composition is
created; a plain `helm install` is refused by the template.

## Why the quota has a LimitRange beside it

A ResourceQuota on `requests` and `limits` refuses any pod whose containers declare neither. The LimitRange gives a
container that declares nothing a request and a limit, so a quota never refuses a pod only because it was silent.

## Why `namespace` is required in the schema

The form must say it is mandatory, and an environment with no name has no meaning. The schema's root `required`
becomes a mandatory field of the generated kind, so every emitter of this kind (the form, a manifest) must set it.
The CompositionDefinition's `ChartImagesRecorded` condition reads `Unknown/NotRendered` for the same reason: the
chart's default values are not a complete install. The chart ships no image, so nothing is lost.
