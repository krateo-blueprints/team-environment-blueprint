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

## Unreleased

- `krateo.io/creates` in `Chart.yaml`: the six kinds an install makes (`core/LimitRange`, `core/Namespace`, `core/ResourceQuota`, `networking.k8s.io/NetworkPolicy`, `rbac.authorization.k8s.io/Role`, `rbac.authorization.k8s.io/RoleBinding`), each with a description. It is held to the render with every input set by `hack/check_creates.py` in the lint workflow (a kind rendered and not declared, or declared and not rendered, fails), and by `tests/creates_test.yaml`. Note for the publisher: the organisation's PUBLISHING.md rule 20 describes this key as stamped at publish in the form `<count> <group>/<Kind>`, without descriptions; this repository authors it in the form `app-with-repo` 0.1.4 publishes, so the day the shared release workflow starts stamping it, the authored value has to move to that form or be removed.
- `sandbox-values.yaml` (chart root): the stand-in for the one required value, `namespace: team-env-sandbox`, so a sandbox install or a render with the sandbox values works. `tests/sandbox_test.yaml` validates it against the schema; `hack/check-render.sh` holds its render to the rules; the install test installs it, waits for Ready and deletes it, and proves the Namespace is gone with the composition. Usage metering is not declared: this chart's standard asks nothing of it and the platform decides.

- `services`: the composition kinds the groups may create in the namespace, by plural resource name, in the fixed group `composition.krateo.io`. One more rule in the admins' and editors' Roles (read-only in the viewers'); no wildcard, slash or subresource (schema pattern, refused at admission and by `hack/check-render.sh`). Empty, the default, renders exactly what it did before. The install test proves it on a real API server with a fixture that enables a served kind: allowed, another kind answered 403, no other namespace, viewers read only, and removing the service takes the rule away in the same Role.
- Groups may be full paths (`/acme/dev`) as well as bare names. The chart already treats a group only as a RoleBinding subject, as given; no object is named from a group, so the Roles and RoleBindings keep their fixed names. Now pinned by helm unittest (`tests/groups_test.yaml`, in the lint workflow) and by a `ci/fullpath-values.yaml` fixture that `hack/check-render.sh` renders and checks. No template or default render changes.
- First version, alpha. One namespace with a quota and limit range, namespaced Roles for admins, editors and
  viewers, and a default-deny network policy with allows for the namespace, DNS and named ingress namespaces.
- Measured on kind 1.36 with core-provider 2.13.175: a composition owns the cluster-scoped Namespace, becomes
  Ready, and deleting it removes the Namespace and its contents. No prerequisite namespace is needed.
