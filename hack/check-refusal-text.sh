#!/usr/bin/env bash
# The chart's own refusals (a reserved namespace, a system: group) say which field is wrong and what is allowed, never the value
# that was entered. The schema would refuse both first, so this renders with the schema skipped to reach the chart's own checks.
# Each planted value is refused and is not in the message. Control: the previous texts (which printed the value) do print it.
# Requires: helm >= 3.16.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CH="$("$ROOT/hack/stamp.sh" 0.0.0)"; S="$(dirname "$CH")"; trap 'rm -rf "$S"' EXIT
NS="tenant-planted-4711"; GRP="system:planted-4712"
render() { helm template t "$1" -f "$1/ci/default-values.yaml" --skip-schema-validation "${@:2}" 2>&1; }
FAILS=0
check() { # check <label> <wanted text> <planted> <output>
  echo "$4" | grep -q "$2" && ! echo "$4" | grep -q "$3" && echo "PASS  $1" || { echo "FAIL  $1: $4"; FAILS=$((FAILS+1)); }
}
check "a reserved namespace is refused by field and rule, not by value" "namespace is reserved by the platform" "$NS" "$(render "$CH" --set "namespace=$NS")"
check "a system: group is refused by rule, not by value" "a group must not start with system:" "$GRP" "$(render "$CH" --set "namespace=ok-team" --set-json "groups.admins=[\"$GRP\"]")"
OLD="$S/old"; cp -R "$CH" "$OLD"
python3 -I - "$OLD/templates/_helpers.tpl" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
for new, old in [
  ('{{- fail "namespace is reserved by the platform and cannot be used for a team environment: it must not start with kube- or tenant-, and must not be krateo-system or default" -}}',
   '{{- fail (printf "namespace %q is reserved: it is reserved by the platform and cannot be used for a team environment" $ns) -}}'),
  ('{{- fail "a group must not start with system:, it is reserved by the cluster" }}',
   '{{- fail (printf "group %q is reserved by the cluster (system:)" .) }}')]:
    assert new in s; s = s.replace(new, old)
open(p, "w").write(s)
PY
o1="$(render "$OLD" --set "namespace=$NS")"; o2="$(render "$OLD" --set "namespace=ok-team" --set-json "groups.admins=[\"$GRP\"]")"
echo "$o1" | grep -q "$NS" && echo "$o2" | grep -q "$GRP" \
  && echo "PASS  control: the previous texts print both planted values" || { echo "FAIL  control: the previous texts did not print the planted values"; FAILS=$((FAILS+1)); }
exit $FAILS
