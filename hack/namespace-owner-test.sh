#!/usr/bin/env bash
# Two environments that name one namespace, through core-provider on a real cluster (an empty kind cluster).
# Version 0.0.1 of the chart under test is packaged WITHOUT the render check and version 0.0.2 with it, so an
# environment that existed before the check is carried across it. Every row prints PASS or FAIL; a FAIL makes the
# script end red. PLANTED=1 packages 0.0.2 without the check too: the rows about the second environment must then FAIL.
#
#   CORE_PROVIDER_VERSION  required.   KUBE_CONTEXT optional.   TRIALS  same-moment pairs, default 5.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
: "${CORE_PROVIDER_VERSION:?set CORE_PROVIDER_VERSION}"
TRIALS="${TRIALS:-5}"; PLANTED="${PLANTED:-}"
sentence="this release does not manage it"
k() { if [ -n "${KUBE_CONTEXT:-}" ]; then kubectl --context "${KUBE_CONTEXT}" "$@"; else kubectl "$@"; fi; }
hm() { if [ -n "${KUBE_CONTEXT:-}" ]; then helm --kube-context "${KUBE_CONTEXT}" "$@"; else helm "$@"; fi; }
work="$(mktemp -d)"
failed=0
step() { printf '\n== %s (%s)\n' "$*" "$(date -u +%H:%M:%S)"; }
row() { if [ "$1" = 0 ]; then echo "PASS  $2"; else echo "FAIL  $2"; failed=$((failed+1)); fi; }
die() { echo "FAIL  setup: $*"; exit 1; }
waitfor() { local t="$1"; shift; local end=$(( $(date +%s) + t )); until "$@" >/dev/null 2>&1; do [ "$(date +%s)" -lt "$end" ] || return 1; sleep 3; done; }

step "core-provider ${CORE_PROVIDER_VERSION}"
hm upgrade --install core-provider-crds oci://ghcr.io/krateo-platformops/charts/core-provider-crds \
  --version "${CORE_PROVIDER_VERSION}" --namespace krateo-system --create-namespace --wait --timeout 8m || die "install core-provider-crds"
hm upgrade --install core-provider oci://ghcr.io/krateo-platformops/charts/core-provider \
  --version "${CORE_PROVIDER_VERSION}" --namespace krateo-system --set apiRefRBAC.enabled=false --wait --timeout 8m || die "install core-provider"

step "two packages of the chart"
for v in 0.0.1 0.0.2; do
  d="${work}/$v/team-environment"; mkdir -p "${work}/$v"; cp -R "${here}/helm/team-environment" "$d"
  sed -i "s/CHART_VERSION/$v/g" "$d/Chart.yaml" "$d/compositiondefinition.yaml"
  if [ "$v" = 0.0.1 ] || [ -n "$PLANTED" ]; then sed -i '/team-environment.namespaceOwner/d' "$d/templates/namespace.yaml"; fi
  echo "$v: check lines in namespace.yaml: $(grep -c namespaceOwner "$d/templates/namespace.yaml")"
  helm package "$d" -d "${work}/charts" >/dev/null || die "package $v"
done
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -keyout "${work}/tls.key" -out "${work}/tls.crt" -subj "/CN=chart-server.chart-server.svc" \
  -addext "subjectAltName=DNS:chart-server.chart-server.svc" 2>/dev/null
k create namespace chart-server || die ns
k -n chart-server create secret tls chart-tls --cert="${work}/tls.crt" --key="${work}/tls.key" || die tls
k -n chart-server create configmap chart-files --from-file="${work}/charts" || die files
printf 'server { listen 8443 ssl; ssl_certificate /tls/tls.crt; ssl_certificate_key /tls/tls.key; root /charts; }\n' > "${work}/default.conf"
k -n chart-server create configmap nginx-conf --from-file=default.conf="${work}/default.conf" || die conf
k apply -f - <<'Y' || die server
apiVersion: apps/v1
kind: Deployment
metadata: {name: chart-server, namespace: chart-server}
spec:
  selector: {matchLabels: {app: chart-server}}
  template:
    metadata: {labels: {app: chart-server}}
    spec:
      containers:
        - name: nginx
          image: public.ecr.aws/nginx/nginx:1.30.9-alpine@sha256:4707e485f8eeab13417ab3204bd04dcfd4e512bfec1ef2d61d60a51ec66f705b
          volumeMounts: [{name: conf, mountPath: /etc/nginx/conf.d}, {name: tls, mountPath: /tls}, {name: charts, mountPath: /charts}]
      volumes:
        - {name: conf, configMap: {name: nginx-conf}}
        - {name: tls, secret: {secretName: chart-tls}}
        - {name: charts, configMap: {name: chart-files}}
---
apiVersion: v1
kind: Service
metadata: {name: chart-server, namespace: chart-server}
spec: {selector: {app: chart-server}, ports: [{port: 443, targetPort: 8443}]}
Y
k -n chart-server rollout status deploy/chart-server --timeout=300s || die rollout

register() { # <version>
  cat <<Y | k apply -f -
apiVersion: core.krateo.io/v1alpha1
kind: CompositionDefinition
metadata: {name: team-environment, namespace: krateo-system}
spec:
  chart: {url: "https://chart-server.chart-server.svc/team-environment-$1.tgz", version: "$1", insecureSkipVerifyTLS: true}
Y
}
served() { [ "$(k -n krateo-system get compositiondefinition team-environment -o jsonpath='{.status.apiVersion}')" = "composition.krateo.io/v${1//./-}" ] \
  && k -n krateo-system wait compositiondefinition/team-environment --for=condition=Ready --timeout=5s; }
register 0.0.1 || die register; waitfor 420 served 0.0.1 || die "definition 0.0.1 not Ready"
res=teamenvironments.composition.krateo.io
order() { # <request namespace> <environment namespace> <admin group>
  local api; api="$(k -n krateo-system get compositiondefinition team-environment -o jsonpath='{.status.apiVersion}')"
  printf 'apiVersion: %s\nkind: TeamEnvironment\nmetadata: {name: env, namespace: %s}\nspec:\n  namespace: %s\n  groups: {admins: [%s]}\n---\n' "$api" "$1" "$2" "$3"
}
mkreq() { k create namespace "$1" >/dev/null || die "namespace $1"; }
ready() { [ "$(k -n "$1" get "$res" env -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')" = True ]; }
releases() { hm list -n "$1" -o json | jq -r '.[] | .status + " " + .chart' ; }
# read into a variable first: with pipefail, `... | grep -q` can turn a true answer into a failure (SIGPIPE)
deployed() { local out; out="$(releases "$1")"; grep -q '^deployed ' <<<"$out"; }
on_version() { local out; out="$(releases "$1")"; grep -qx "deployed team-environment-$2" <<<"$out"; }
# Where the refusal can be read: the order, its events, or the controller that serves the kind.
says() {
  local out
  out="$( { k -n "$1" get "$res" env -o json; k -n "$1" get events -o json
    for p in $(k -n krateo-system get pods -o name); do k -n krateo-system logs "$p" --tail=2000 | grep -F "$1"; done
  } 2>/dev/null )"
  grep -qF "$sentence" <<<"$out"
}
where_says() { # which of the three carries it, for the report
  echo "  in the order's status:  $(k -n "$1" get "$res" env -o json | grep -cF "$sentence")"
  echo "  in the order's events:  $(k -n "$1" get events -o json | grep -cF "$sentence")"
}
# Everything of one environment that must not change under another one's feet.
snap() { {
  k get namespace "$1" -o json | jq -S '{uid:.metadata.uid, rv:.metadata.resourceVersion, labels:.metadata.labels, annotations:.metadata.annotations}'
  k -n "$1" get role,rolebinding,limitrange,networkpolicy -o json | jq -S '[.items[]|{kind,name:.metadata.name,uid:.metadata.uid,rv:.metadata.resourceVersion,subjects,rules,spec,labels:.metadata.labels}]'
  k -n "$1" get resourcequota -o json | jq -S '[.items[]|{name:.metadata.name,uid:.metadata.uid,spec,labels:.metadata.labels,annotations:.metadata.annotations}]'
} 2>&1; }
# the groups bound in a namespace (the controller's own ServiceAccount binding is not one)
subjects() { k -n "$1" get rolebinding -o json | jq -r '[.items[].subjects[]? | select(.kind=="Group") | .name] | unique | join(" ")'; }
dump() { echo "--- $1"; k -n "$1" get "$res" env -o jsonpath='{.status.conditions}'; echo; releases "$1"; }

step "R1 an environment from before the check"
mkreq req-a; order req-a env-x team-a | k apply -f - || die "order A"
waitfor 420 ready req-a; row $? "R1 the first environment is Ready (0.0.1)"
uid="$(k get ns env-x -o jsonpath='{.metadata.uid}')"
deployed req-a; row $? "R1 its release is seen as deployed (so that 'no deployed release' below means something)"

step "R2 the definition moves to the version with the check"
register 0.0.2; waitfor 420 served 0.0.2; row $? "R2 definition 0.0.2 Ready"
waitfor 420 on_version req-a 0.0.2; row $? "R2 the existing environment is upgraded to 0.0.2"
waitfor 300 ready req-a; row $? "R2 and it is Ready"
[ "$(k get ns env-x -o jsonpath='{.metadata.uid}')" = "$uid" ]; row $? "R2 same namespace (UID)"
sleep 90
snap env-x > "${work}/before.json"

step "R3 a second environment with the same namespace"
mkreq req-b; order req-b env-x team-b | k apply -f - || die "order B"
waitfor 240 says req-b; row $? "R3 the refusal sentence is reported for the second"
sleep 150
where_says req-b
ready req-a; row $? "R3 the first reads Ready (so that 'not Ready' below means something)"
! ready req-b; row $? "R3 the second is not Ready"
deployed req-a; row $? "R3 the first reads as deployed (so that 'no deployed release' below means something)"
! deployed req-b; row $? "R3 the second has no deployed release"
snap env-x > "${work}/after.json"
diff "${work}/before.json" "${work}/after.json"; row $? "R3 nothing of the first changed (namespace UID and marks, roles, bindings, policies, limits, quota)"
[ "$(subjects env-x)" = team-a ]; row $? "R3 bindings name only the first group: $(subjects env-x)"
dump req-b

step "R4 the first is changed while the second is refused"
k -n req-a patch "$res" env --type merge -p '{"spec":{"quota":{"pods":25}}}'
quota25() { [ "$(k -n env-x get resourcequota team-environment -o jsonpath='{.spec.hard.pods}')" = 25 ]; }
waitfor 300 quota25; row $? "R4 the change is applied"
waitfor 300 ready req-a; row $? "R4 the first is Ready"
[ "$(k get ns env-x -o jsonpath='{.metadata.uid}')" = "$uid" ]; row $? "R4 same namespace (UID)"
sleep 90; snap env-x > "${work}/before.json"

step "R5 the second is deleted"
k -n req-b delete "$res" env --timeout=420s; row $? "R5 the second is deleted and does not hang"
sleep 90
snap env-x > "${work}/after.json"
diff "${work}/before.json" "${work}/after.json"; row $? "R5 the first is as it was"
[ "$(k get ns env-x -o jsonpath='{.metadata.uid}{.metadata.deletionTimestamp}')" = "$uid" ]; row $? "R5 the namespace is there and not being deleted"
ready req-a; row $? "R5 the first is Ready"
dump req-a

if [ -n "$PLANTED" ]; then printf '\nrows failed: %d\n' "$failed"; [ "$failed" = 0 ]; exit; fi

step "R6 a namespace that nothing manages"
k create namespace own-x >/dev/null; k label namespace own-x keep=me >/dev/null; k -n own-x create configmap mine --from-literal=a=b >/dev/null
ownrv="$(k get ns own-x -o jsonpath='{.metadata.uid} {.metadata.resourceVersion}')"
mkreq req-c; order req-c own-x team-c | k apply -f -
waitfor 240 says req-c; row $? "R6 refused with the sentence"
sleep 90
[ "$(k get ns own-x -o jsonpath='{.metadata.uid} {.metadata.resourceVersion}')" = "$ownrv" ]; row $? "R6 the namespace is unchanged"
[ -z "$(k -n own-x get role,rolebinding,resourcequota -o name)" ]; row $? "R6 nothing was created in it"
k -n req-c delete "$res" env --timeout=420s; row $? "R6 the refused environment is deleted"
sleep 30
k -n own-x get configmap mine >/dev/null; row $? "R6 the namespace and its content are still there"

step "R7 delete, then the same name again"
k -n req-a delete "$res" env --timeout=420s; row $? "R7 the first is deleted"
gone() { ! k get ns "$1"; }
waitfor 420 gone env-x; row $? "R7 its namespace is gone"
order req-a env-x team-a | k apply -f -; waitfor 420 ready req-a; row $? "R7 a new environment of the same name is Ready"

step "R8 two environments at the same moment, ${TRIALS} pairs"
both=0; one=0; none=0
for i in $(seq 1 "$TRIALS"); do
  mkreq "left-$i"; mkreq "right-$i"
  { order "left-$i" "pair-$i" left; order "right-$i" "pair-$i" right; } >> "${work}/pairs.yaml"
done
k apply -f "${work}/pairs.yaml"
sleep 270
for i in $(seq 1 "$TRIALS"); do
  l=0; r=0; deployed "left-$i" && l=1; deployed "right-$i" && r=1
  lr=0; rr=0; ready "left-$i" && lr=1; ready "right-$i" && rr=1
  owner="$(k get ns "pair-$i" -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-namespace}')"
  echo "pair $i: deployed left=$l right=$r ready left=$lr right=$rr namespace marked for=$owner bindings=$(subjects "pair-$i")"
  echo "  left:  $(releases "left-$i" | tr '\n' ' ')"; echo "  right: $(releases "right-$i" | tr '\n' ' ')"
  case $((l+r)) in 2) both=$((both+1));; 1) one=$((one+1));; *) none=$((none+1));; esac
done
echo "same moment: one of the two installed in $one pairs, both in $both, neither in $none"
[ "$both" = 0 ] && [ "$none" = 0 ]; row $? "R8 exactly one of two installs in every pair"
lost=0
for i in $(seq 1 "$TRIALS"); do
  owner="$(k get ns "pair-$i" -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-namespace}')"
  case "$owner" in left-*) other="right-$i";; *) other="left-$i";; esac
  puid="$(k get ns "pair-$i" -o jsonpath='{.metadata.uid}')"
  k -n "$other" delete "$res" env --timeout=420s || { echo "pair $i: deleting $other hung"; lost=$((lost+1)); }
  sleep 30
  if [ "$(k get ns "pair-$i" -o jsonpath='{.metadata.uid}{.metadata.deletionTimestamp}')" != "$puid" ]; then
    echo "pair $i: deleting $other, which does not hold the namespace, took it away"; lost=$((lost+1))
  fi
done
[ "$lost" = 0 ]; row $? "R8 deleting the other of each pair leaves the namespace (problems: $lost)"

printf '\nrows failed: %d\n' "$failed"
[ "$failed" = 0 ]
