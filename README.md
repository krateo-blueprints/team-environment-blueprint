# team-environment-blueprint

## What is this

A [Krateo](https://krateo.io) blueprint that gives a team or a project its own environment inside a cluster you
already own, from the install form alone. It needs no cloud account and no operator.

One Team environment is:

- **one namespace**, with a Pod Security level enforced
- **a ResourceQuota and a LimitRange**, so the team has a ceiling and every container has defaults
- **namespaced access** for the groups you name: admins, editors and viewers of that namespace, as Roles and
  RoleBindings
- **a default-deny NetworkPolicy** plus explicit allows: traffic inside the namespace, DNS, and optionally
  traffic in from a named gateway or ingress namespace

Deleting the environment deletes the namespace, and everything the team put in it.

**Network policies need a network plugin that enforces them.** The cluster's CNI must enforce `NetworkPolicy` (Calico, Cilium and
others do; a cluster without such a plugin accepts the objects and ignores them, so the namespace is then NOT isolated).
The chart runs on any Kubernetes cluster (`krateo.io/runs-on: any-cluster`).

### The rules it keeps

| rule | how it is met |
|---|---|
| Nothing is created or edited in `krateo-system` or in the platform's own tenancy namespaces | the namespace name is chosen by you and refused at admission, at render and in CI if it is `krateo-system`, `default`, `kube-*` or starts with the platform's tenancy prefix; every object is in the one namespace the chart creates; `hack/check-render.sh` fails the build otherwise |
| No ClusterRole and no ClusterRoleBinding | three small namespaced Roles, duplicated on purpose, and RoleBindings to those Roles only; no rule uses a wildcard, `escalate`, `bind` or `impersonate` |
| The quota subdivides and never extends | one ceiling for this namespace; it subdivides only where something already bounds the whole cluster; see [below](#the-quota-subdivides-it-never-extends) |
| The wording is "Team environment" | the check above fails the build if the reserved word appears in the chart's name, titles, descriptions or render |

### The quota subdivides, it never extends

The ResourceQuota in this namespace is one ceiling for **this namespace only**. A quota applies only to its own
namespace: it is not drawn from, and not bounded by, a quota in any other namespace, and nothing here syncs one in.
So the quota subdivides what is already bounded, and never extends it, **only where something already bounds
everything the cluster can run**: inside a child platform, where the quota of the host namespace bounds all that the
child runs, or on a cluster whose owner holds the limits. A new namespace made for a user whose limit is a quota in
that user's own namespace is outside that limit, so this blueprint must not be offered to such users: on a
platform that bounds users by a quota in their own namespace, register it only for administrators, or do not
register it there. The chart cannot check this: it does not know who asks or where it runs.

## Install

Published to `oci://ghcr.io/krateo-blueprints/charts/team-environment`, on the marketplace channel `blueprints`.
Install it from the Marketplace, fill in the form, and core-provider serves the `TeamEnvironment` kind:

```yaml
apiVersion: composition.krateo.io/v0-1-0   # follows the chart version: v0-1-0 is 0.1.0
kind: TeamEnvironment
metadata:
  name: payments
  namespace: team-requests          # where the request lives; it is not the environment
spec:
  namespace: payments-dev           # the environment, created for you
  groups:
    admins: [payments-leads]
    editors: [payments-devs]
    viewers: [payments-support]
```

The one required value is the name of the namespace. See [docs/usage.md](docs/usage.md).

Who can see the blueprint in the portal is not decided by this chart: whoever registers its CompositionDefinition
(the installer, or an admin applying the file the chart ships) must also grant the reader groups `list` on
`compositiondefinitions.core.krateo.io` in the definition's namespace.

## Configure

| value | default | what it is |
|---|---|---|
| `namespace` | none, required | the namespace to create; it must not exist: a namespace that the release does not already manage is refused |
| `podSecurity` | `baseline` | Pod Security Admission level enforced: `privileged`, `baseline` or `restricted` |
| `groups.admins`, `.editors`, `.viewers` | `[]` | groups named by your identity provider; an empty list creates nothing for that level |
| `services` | `[]` | blueprints the groups may create here: plural resource names of composition kinds (group `composition.krateo.io`, no wildcard), added to the admins' and editors' Roles and read-only to the viewers'; empty adds nothing |
| `quota.*` | 20 pods, 4/8 CPU, 8Gi/16Gi memory, 10 PVCs, 10 Services | the ResourceQuota |
| `limitRange.*` | 100m/128Mi requested, 500m/512Mi limited | what a container gets when it declares nothing |
| `networkPolicy.allowSameNamespace` | `true` | pods of the namespace may talk to each other |
| `networkPolicy.allowDnsEgress`, `.dnsNamespace` | `true`, `kube-system` | DNS egress to the cluster DNS pods |
| `networkPolicy.ingressFromNamespaces` | `[]` | namespaces that may send traffic in, for example a gateway's |

The schema is closed: an unknown value is refused. See [docs/configuration.md](docs/configuration.md).

## Examples

[examples/basic](examples/basic) is an environment for a team with its three groups and an ingress namespace.

## Docs

- [docs/overview.md](docs/overview.md): what the chart renders and why
- [docs/configuration.md](docs/configuration.md): every value, its limits and default
- [docs/usage.md](docs/usage.md): installing, what the groups can do, deleting
- [docs/api.md](docs/api.md): the generated kind and served version
- [docs/examples.md](docs/examples.md): the examples
- [docs/release.md](docs/release.md): how to release, and the install test
- [docs/log.md](docs/log.md): what changed and why

## Develop & release

```sh
hack/check-render.sh                       # renders every ci fixture and holds it to the rules; refuses what it must
helm lint --strict "$(hack/stamp.sh)" -f helm/team-environment/ci/full-values.yaml
CORE_PROVIDER_VERSION=2.13.175 hack/install-test.sh   # on a kind cluster, Kubernetes 1.36 or later
```

A release is a plain `X.Y.Z` tag on `main`, after `lint` passed on the commit. See [docs/release.md](docs/release.md).
