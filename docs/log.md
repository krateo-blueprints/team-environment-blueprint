---
type: Log
title: team-environment changelog
description: Notable changes to the team-environment blueprint, with the measurements that settled each decision.
resource: team-environment
tags:
  - krateo
  - blueprint
  - namespace
  - rbac
timestamp: 2026-12-14T00:00:00+00:00
---
# Changelog

## 0.1.4: a namespace the release does not manage is refused

An environment whose `namespace` already exists is refused at render, unless this release manages it: "the namespace
already exists and this release does not manage it: choose another name". An upgrade and the periodic reconciliation
pass. The check reads the cluster at render time, so `helm template` does not see it. `hack/namespace-owner-test.sh`
holds this on a real cluster; of two environments it creates at the same moment for one namespace, one is installed and
the other is refused.

## 0.1.2: the Marketplace lists it

`krateo.io/kind` was `blueprint` and `krateo.io/category` was `security`; neither is in the Marketplace vocabulary (PUBLISHING.md
rules 17 and 18: kind is `page-set` or `outcome`, category one of virtual-machine, kubernetes-cluster, database, storage, network,
identity, environment), so the Marketplace would not have listed the chart. Now `kind: outcome` (it delivers a working result from
its form alone), `category: environment`, `maturity: alpha`, and `runs-on: any-cluster` (rule 24). New `hack/check_marketplace.py`
holds the four to the vocabulary, which lint fetches from the charts repository at a pinned commit; its self-test plants each fault.
README says a NetworkPolicy needs a plugin that enforces it. No `krateo.io/requires-*`: the chart creates only core and RBAC kinds.

## Unreleased

- `krateo.io/creates` in `Chart.yaml`, in the form PUBLISHING.md rule 20 defines and the portal reads: `<count> <group>/<Kind>` per line, sorted, no description (`1 core/LimitRange`, `1 core/Namespace`, `1 core/ResourceQuota`, `4 networking.k8s.io/NetworkPolicy`, `3 rbac.authorization.k8s.io/Role`, `3 rbac.authorization.k8s.io/RoleBinding`), counted over the render with every input set. `hack/check_creates.py` holds it to that render in the lint workflow (a kind rendered and not declared, declared and not rendered, or counted differently fails), and `tests/creates_test.yaml` pins what each template renders. It is authored because the chart's own defaults cannot render (`namespace` is required), so the publisher's single default render would write nothing. An earlier draft of this change used the described form `group/Kind: text` that app-with-repo publishes; the portal reads only the count form, so that draft would have shown "unknown".
- `sandbox-values.yaml` (chart root): the stand-in for the one required value, `namespace: team-env-sandbox`, so a render or an install test without further input works. (Corrected: the blueprint sandbox does not install this chart, because it creates a Namespace and NetworkPolicies.) `tests/sandbox_test.yaml` validates it against the schema; `hack/check-render.sh` holds its render to the rules; the install test installs it, waits for Ready and deletes it, and proves the Namespace is gone with the composition. Usage metering is not declared: this chart's standard asks nothing of it and the platform decides.

- `services`: the composition kinds the groups may create in the namespace, by plural resource name, in the fixed group `composition.krateo.io`. One more rule in the admins' and editors' Roles (read-only in the viewers'); no wildcard, slash or subresource (schema pattern, refused at admission and by `hack/check-render.sh`). Empty, the default, renders exactly what it did before. The install test proves it on a real API server with a fixture that enables a served kind: allowed, another kind answered 403, no other namespace, viewers read only, and removing the service takes the rule away in the same Role.
- Groups may be full paths (`/acme/dev`) as well as bare names. The chart already treats a group only as a RoleBinding subject, as given; no object is named from a group, so the Roles and RoleBindings keep their fixed names. Now pinned by helm unittest (`tests/groups_test.yaml`, in the lint workflow) and by a `ci/fullpath-values.yaml` fixture that `hack/check-render.sh` renders and checks. No template or default render changes.
- First version, alpha. One namespace with a quota and limit range, namespaced Roles for admins, editors and
  viewers, and a default-deny network policy with allows for the namespace, DNS and named ingress namespaces.
- Measured on kind 1.36 with core-provider 2.13.175: a composition owns the cluster-scoped Namespace, becomes
  Ready, and deleting it removes the Namespace and its contents. No prerequisite namespace is needed.
