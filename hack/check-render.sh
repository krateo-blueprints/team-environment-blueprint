#!/usr/bin/env bash
# Holds the render to the rules this blueprint is reviewed against, for every fixture in ci/. A rule that is not
# checked here is a comment, so each one is a command:
#
#   1. nothing in krateo-system, kube-*, default or a namespace the platform reserves for its own tenancy model;
#      one Namespace, and every other object lands in it
#   2. no ClusterRole, no ClusterRoleBinding, nothing cluster-scoped but the Namespace; every RoleBinding names a
#      namespaced Role and binds Groups only
#   3. the quota is one namespaced ResourceQuota (it subdivides; nothing here can raise another quota)
#   4. the word the platform reserves for its own tenancy model appears in no name, title or description
#
# Then the controls: values the chart must refuse are refused, so a check that passes everything cannot pass.
# Usage: hack/check-render.sh [chart-dir]   (default: the stamped chart)
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
chart="${1:-$("${here}/hack/stamp.sh")}"
word="ten""ant"   # spelled in two pieces so this file does not trip the check it runs on
fail() { echo "::error::$*" >&2; exit 1; }
shopt -s nullglob
fixtures=("${chart}"/ci/*-values.yaml)
[ ! -f "${chart}/sandbox-values.yaml" ] || fixtures+=("${chart}/sandbox-values.yaml")   # what the sandbox installs obeys the same rules
[ "${#fixtures[@]}" -gt 0 ] || fail "no ci/*-values.yaml in ${chart}"

for f in "${fixtures[@]}"; do
  base="$(basename "$f")"
  r="$(helm template t "${chart}" -f "$f" --set global.compositionId=r0123456789ab)"
  docs="$(yq -N 'select(.kind) | [.kind, (.metadata.namespace // "-"), .metadata.name] | join(" ")' <<< "$r")"

  # 2. kinds
  bad="$(awk '{print $1}' <<< "$docs" | sort -u | grep -vxE 'Namespace|ResourceQuota|LimitRange|Role|RoleBinding|NetworkPolicy' || true)"
  [ -z "$bad" ] || fail "${base}: the render holds kinds this blueprint must not ship: ${bad}"
  # 1. one namespace, everything inside it
  [ "$(awk '$1=="Namespace"' <<< "$docs" | wc -l | tr -d ' ')" = 1 ] || fail "${base}: expected exactly one Namespace"
  ns="$(awk '$1=="Namespace"{print $3}' <<< "$docs")"
  case "$ns" in krateo-system|default|kube-*|"${word}"-*) fail "${base}: the render creates the reserved namespace ${ns}" ;; esac
  stray="$(awk -v ns="$ns" '$1!="Namespace" && $2!=ns' <<< "$docs")"
  [ -z "$stray" ] || fail "${base}: objects outside the namespace ${ns}: ${stray}"
  # 2. bindings
  yq -N 'select(.kind=="RoleBinding") | .roleRef.kind' <<< "$r" | grep -vx Role && fail "${base}: a RoleBinding names something other than a Role" || true
  yq -N 'select(.kind=="RoleBinding") | .subjects[].kind' <<< "$r" | grep -vx Group && fail "${base}: a RoleBinding binds something other than a Group" || true
  # No Role grants through a wildcard or the escalation verbs.
  yq -N 'select(.kind=="Role") | .rules[] | (.apiGroups[], .resources[], .verbs[])' <<< "$r" | grep -xE '\*|escalate|bind|impersonate' && fail "${base}: a Role uses a wildcard or escalate, bind or impersonate" || true
  # 3. one quota, and the network is denied by default
  [ "$(awk '$1=="ResourceQuota"' <<< "$docs" | wc -l | tr -d ' ')" = 1 ] || fail "${base}: expected exactly one ResourceQuota"
  grep -qx "NetworkPolicy ${ns} default-deny" <<< "$docs" || fail "${base}: no default-deny NetworkPolicy"
  # 4. the word
  if grep -qi "$word" <<< "$r"; then fail "${base}: the render uses the reserved word"; fi
  echo "ok: ${base} renders $(wc -l <<< "$docs" | tr -d ' ') objects in ${ns}"
done

# 4. no name, title or description in the chart metadata or the schema uses the word. The schema's CEL rule and the
# template guard must spell the reserved prefix to refuse it; they are rules, not names, titles or descriptions.
grep -qi "$word" "${chart}/Chart.yaml" && fail "Chart.yaml uses the reserved word"
jq -r '.. | objects | (.title?, .description?, .message?) | strings' "${chart}/values.schema.json" | grep -qi "$word" \
  && fail "values.schema.json: a title, description or message uses the reserved word"
jq -r '.. | objects | .["x-kubernetes-validations"]? // empty | .[].message' "${chart}/values.schema.json" | grep -qi "$word" \
  && fail "values.schema.json: a validation message uses the reserved word"
grep -rqi "$word" "${chart}/compositiondefinition.yaml" && fail "compositiondefinition.yaml uses the reserved word"
echo "ok: no name, title or description uses the reserved word"

# Controls: each must be REFUSED. A refusal for the wrong reason would pass, so each names its own message.
refuse() { # <message to find> <helm args...>
  local want="$1"; shift
  if out="$(helm template t "${chart}" --set global.compositionId=r0123456789ab "$@" 2>&1)"; then
    fail "control: helm rendered, it had to refuse (${want})"
  fi
  grep -q "$want" <<< "$out" || fail "control: refused, but not for '${want}': ${out}"
}
refuse "missing property 'namespace'"
for n in krateo-system default kube-public "${word}-acme"; do refuse "is reserved by the platform" --set "namespace=${n}"; done
refuse "is reserved by the cluster" --set namespace=ok --set 'groups.viewers[0]=system:masters'
# A service is a plural resource name: a wildcard, a subresource, a slash or an uppercase name never reaches a Role.
for bad in '*' 'webapps/status' 'apps/webapps' 'WebApps'; do
  refuse "services.0" --set namespace=ok --set "services[0]=${bad}"
done
# And an enabled service lands in the one group, with no wildcard and no escalation verb (the loop above for every fixture already
# checks that); here the services fixture must really carry the rule it exists to carry.
svc_render="$(helm template t "${chart}" -f "${chart}/ci/services-values.yaml" --set global.compositionId=r0123456789ab)"
svc_rules="$(yq -N 'select(.kind=="Role") | .rules[] | select(.apiGroups[0]=="composition.krateo.io") | .resources[]' <<< "${svc_render}")"
grep -qx teamenvironments <<< "${svc_rules}" || fail "control: the services fixture renders no composition rule"
echo "ok: the reserved names and groups are refused, a missing namespace is refused, and so is a service that is not a plain resource name"
