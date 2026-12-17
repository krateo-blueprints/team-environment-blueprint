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

- Groups may be full paths (`/acme/dev`) as well as bare names. The chart already treats a group only as a RoleBinding subject, as given; no object is named from a group, so the Roles and RoleBindings keep their fixed names. Now pinned by helm unittest (`tests/groups_test.yaml`, in the lint workflow) and by a `ci/fullpath-values.yaml` fixture that `hack/check-render.sh` renders and checks. No template or default render changes.
- First version, alpha. One namespace with a quota and limit range, namespaced Roles for admins, editors and
  viewers, and a default-deny network policy with allows for the namespace, DNS and named ingress namespaces.
- Measured on kind 1.36 with core-provider 2.13.175: a composition owns the cluster-scoped Namespace, becomes
  Ready, and deleting it removes the Namespace and its contents. No prerequisite namespace is needed.
