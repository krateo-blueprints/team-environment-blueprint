---
type: Runbook
title: Releasing the team-environment blueprint
description: How a release is cut, what release-oci checks, and what the install test proves before a version is called installable.
resource: team-environment
tags:
  - krateo
  - blueprint
  - namespace
  - rbac
timestamp: 2026-12-14T00:00:00+00:00
---
# Release

## The tag rule

Tag a plain `X.Y.Z` on `main`, after `lint` passed on that commit. The tag is the published chart version and the
CompositionDefinition's version: `helm/team-environment/Chart.yaml` and `compositiondefinition.yaml` carry the
`CHART_VERSION` placeholder, which `release-oci.yaml` stamps from the tag. The served apiVersion follows the version
(`composition.krateo.io/v0-1-0`), so a version bump on a cluster with live environments is a migration of them.

## What a release does

`release-oci.yaml` calls the organisation's shared `release-oci` workflow, channel `blueprints`: it checks that
lint passed on the commit, that the version is a plain `X.Y.Z`, that the token is present, and the index's content
gate; pushes to `oci://ghcr.io/krateo-blueprints/charts/team-environment`; and indexes the archive GHCR holds. A
final job asserts the package is exactly `team-environment-<tag>.tgz`. A manual run is a dry run by default.

The package carries `values.schema.json` and `compositiondefinition.yaml`. It does not carry `ci/`: `.helmignore`
keeps the fixtures out, and `lint` fails if they get in.

## The install test

`hack/install-test.sh`, run by `install-test.yaml` on a kind cluster (Kubernetes 1.36), proves what a render cannot:

1. core-provider is installed from its documented standalone charts, at a pinned version.
2. The chart's own `compositiondefinition.yaml` is applied, pointing at the package built from the checkout, and
   reaches Ready.
3. For every `ci/*-values.yaml`: a composition is created, reaches Ready, every object `helm template` renders for
   those values exists, and `status.managed` lists as many children as the render has objects.
4. The composition is deleted: every rendered object is gone, nothing labelled with the composition's id is left
   in any listable kind, and the Helm release record is gone.

Nothing in the script names this chart's kinds. To test a chart that is already published, set `CHART_URL` and
`CHART_VERSION` (and `CHART_DIGEST` for an `oci://` chart): core-provider then pulls that artifact, which is the
shape a per-release test of an exact digest takes.

## The CRD generation check

`lint` also runs `hack/crdgen-check` (Go 1.26, plumbing crdgen v1.134.0), which puts `values.schema.json` through
core-provider's own CRD generator. It fails on a generation error (for example a CRD default that does not satisfy
its own field's schema, which would leave the CompositionDefinition with no CRD) and on any `ConstraintDropped`, `StructureLoosened`, `AcceptanceNarrowed`, `DefaultDropped` or
`DefaultContradictsSchema` not listed, with a reason, in `hack/crdgen-check/allow.txt`. Two schemas in `testdata/` must be refused first, so a checker
that accepts everything cannot pass. It also requires the CEL rules of the schema (5 today: the reserved names, the
immutable namespace, and the `system:` groups) to be present in the generated CRD. This chart's CompositionDefinition has no `spec.apiRef`; a blueprint that adds one
must ship its RESTAction beside the CompositionDefinition, never inside the chart.
