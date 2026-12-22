#!/usr/bin/env bash
# The install test: a chart is not "installs" because it renders. This installs it the way a user gets it, through
# core-provider, and proves the whole lifecycle on a real cluster:
#
#   install core-provider -> register the chart's CompositionDefinition -> Ready
#   -> for every fixture in <chart>/ci/*-values.yaml: create a composition, wait Ready, check that every object the
#      chart renders for those values exists, and that the composition lists as many managed children as the render
#      has objects
#   -> delete the composition -> every rendered object is gone and nothing carrying the composition's id is left.
#
# It is general on purpose. Nothing here names a kind, a namespace or an object of this chart: the expected set is
# whatever `helm template` renders for the fixture, so the same script tests any blueprint that has a ci/ directory.
# The one thing it assumes is the layout of this repository: <chart-dir>/{Chart.yaml,compositiondefinition.yaml,ci/}.
#
# The chart is served to the cluster from inside it (an nginx with a self-signed certificate, reached by core-provider
# with insecureSkipVerifyTLS), so the test needs no registry and no network beyond the images. To test a chart that is
# already published, set CHART_URL (and CHART_VERSION): the local package and server are then skipped, and the exact
# artifact core-provider pulls is the one under test. CHART_DIGEST pins it to one OCI manifest (oci:// only).
#
# Environment:
#   KUBE_CONTEXT           kubectl/helm context. Default: the current one.
#   CHART_DIR              default helm/team-environment
#   CORE_PROVIDER_VERSION  core-provider and core-provider-crds chart version. Required: a test that follows "latest"
#                          is not reproducible.
#   CHART_URL, CHART_VERSION, CHART_DIGEST   test a published chart instead of the local package.
#   READY_TIMEOUT          seconds to wait for each Ready. Default 420.
#   DELETE_TIMEOUT         seconds to wait for each deletion. Default 420.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
CHART_DIR="${CHART_DIR:-${here}/helm/team-environment}"
READY_TIMEOUT="${READY_TIMEOUT:-420}"
DELETE_TIMEOUT="${DELETE_TIMEOUT:-420}"
: "${CORE_PROVIDER_VERSION:?set CORE_PROVIDER_VERSION: the core-provider chart version to install}"

k() { if [ -n "${KUBE_CONTEXT:-}" ]; then kubectl --context "${KUBE_CONTEXT}" "$@"; else kubectl "$@"; fi; }
hm() { if [ -n "${KUBE_CONTEXT:-}" ]; then helm --kube-context "${KUBE_CONTEXT}" "$@"; else helm "$@"; fi; }
# kget <kind> <namespace-or-dash> <name>: get one object, namespaced or cluster-scoped.
kget() { if [ "$2" = "-" ]; then k get "$1" "$3" -o name; else k get "$1" "$3" -n "$2" -o name; fi; }

step() { printf '\n== %s\n' "$*"; }
fail() { printf '::error::%s\n' "$*" >&2; exit 1; }

chart_name="$(yq -r .name "${CHART_DIR}/Chart.yaml")"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

# ---------------------------------------------------------------------------------------------------------------
step "core-provider ${CORE_PROVIDER_VERSION}"
# The documented standalone install (core-provider docs/usage.md): the CRDs chart first, at the same version.
# apiRefRBAC needs authn and snowplow, which a bare cluster does not have.
hm upgrade --install core-provider-crds oci://ghcr.io/krateo-platformops/charts/core-provider-crds \
  --version "${CORE_PROVIDER_VERSION}" --namespace krateo-system --create-namespace --wait --timeout 5m
hm upgrade --install core-provider oci://ghcr.io/krateo-platformops/charts/core-provider \
  --version "${CORE_PROVIDER_VERSION}" --namespace krateo-system --set apiRefRBAC.enabled=false --wait --timeout 8m

# ---------------------------------------------------------------------------------------------------------------
step "the chart"
if [ -n "${CHART_URL:-}" ]; then
  : "${CHART_VERSION:?set CHART_VERSION with CHART_URL}"
  chart_url="${CHART_URL}"; chart_version="${CHART_VERSION}"; insecure=false
  echo "testing the published chart ${chart_url} ${chart_version}"
  # Fixtures still come from the checkout, so the checkout must be the commit the published chart was built from.
  src="${CHART_DIR}"
else
  chart_version="0.0.1"
  src="${work}/${chart_name}"
  cp -R "${CHART_DIR}" "${src}"
  # The release stamps the CHART_VERSION placeholder in Chart.yaml and compositiondefinition.yaml; so does this.
  sed -i.bak "s/CHART_VERSION/${chart_version}/g" "${src}/Chart.yaml" "${src}/compositiondefinition.yaml"
  rm -f "${src}"/*.bak
  helm package "${src}" -d "${work}" >/dev/null
  tgz="${work}/${chart_name}-${chart_version}.tgz"
  # The package must not carry the fixtures (PUBLISHING.md: ci/ stays out of the archive).
  if tar tzf "${tgz}" | grep -q "^${chart_name}/ci/"; then fail "the package carries ci/; .helmignore must keep it out"; fi

  openssl req -x509 -newkey rsa:2048 -nodes -days 2 -keyout "${work}/tls.key" -out "${work}/tls.crt" \
    -subj "/CN=chart-server.chart-server.svc" \
    -addext "subjectAltName=DNS:chart-server.chart-server.svc,DNS:chart-server.chart-server.svc.cluster.local" 2>/dev/null
  k create namespace chart-server --dry-run=client -o yaml | k apply -f -
  k -n chart-server create secret tls chart-tls --cert="${work}/tls.crt" --key="${work}/tls.key" --dry-run=client -o yaml | k apply -f -
  k -n chart-server create configmap chart-files --from-file="${tgz}" --dry-run=client -o yaml | k apply -f -
  cat > "${work}/default.conf" <<'EOF'
server { listen 8443 ssl; ssl_certificate /tls/tls.crt; ssl_certificate_key /tls/tls.key; root /charts; location / { autoindex on; } }
EOF
  k -n chart-server create configmap nginx-conf --from-file=default.conf="${work}/default.conf" --dry-run=client -o yaml | k apply -f -
  k apply -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata: {name: chart-server, namespace: chart-server}
spec:
  replicas: 1
  selector: {matchLabels: {app: chart-server}}
  template:
    metadata: {labels: {app: chart-server}}
    spec:
      containers:
        - name: nginx
          image: public.ecr.aws/nginx/nginx:1.30.9-alpine@sha256:4707e485f8eeab13417ab3204bd04dcfd4e512bfec1ef2d61d60a51ec66f705b
          ports: [{containerPort: 8443}]
          volumeMounts:
            - {name: conf, mountPath: /etc/nginx/conf.d}
            - {name: tls, mountPath: /tls}
            - {name: charts, mountPath: /charts}
      volumes:
        - {name: conf, configMap: {name: nginx-conf}}
        - {name: tls, secret: {secretName: chart-tls}}
        - {name: charts, configMap: {name: chart-files}}
---
apiVersion: v1
kind: Service
metadata: {name: chart-server, namespace: chart-server}
spec:
  selector: {app: chart-server}
  ports: [{port: 443, targetPort: 8443}]
EOF
  k -n chart-server rollout status deploy/chart-server --timeout=300s
  chart_url="https://chart-server.chart-server.svc/${chart_name}-${chart_version}.tgz"
  insecure=true
fi

# ---------------------------------------------------------------------------------------------------------------
step "register the CompositionDefinition (the file the chart ships)"
# The shipped file, with only where to fetch the chart changed: so a broken name, namespace or shape in
# compositiondefinition.yaml fails here and not in the Marketplace.
cd_file="${work}/cd.yaml"
URL="${chart_url}" VER="${chart_version}" \
  yq '.spec.chart.url = strenv(URL) | .spec.chart.version = strenv(VER)' "${src}/compositiondefinition.yaml" > "${cd_file}"
if [ "${insecure}" = true ]; then yq -i '.spec.chart.insecureSkipVerifyTLS = true' "${cd_file}"; fi
if [ -n "${CHART_DIGEST:-}" ]; then DIGEST="${CHART_DIGEST}" yq -i '.spec.chart.digest = strenv(DIGEST)' "${cd_file}"; fi
cd_name="$(yq -r .metadata.name "${cd_file}")"
cd_ns="$(yq -r .metadata.namespace "${cd_file}")"
k apply -f "${cd_file}"
k -n "${cd_ns}" wait "compositiondefinition/${cd_name}" --for=condition=Ready --timeout="${READY_TIMEOUT}s"
cd_json="$(k -n "${cd_ns}" get "compositiondefinition/${cd_name}" -o json)"
cr_api="$(jq -r .status.apiVersion <<< "${cd_json}")"
cr_kind="$(jq -r .status.kind <<< "${cd_json}")"
cr_resource="$(jq -r .status.resource <<< "${cd_json}").$(jq -r '.status.managed.group' <<< "${cd_json}")"
echo "the definition serves ${cr_kind} at ${cr_api}"
[ -n "${cr_kind}" ] && [ "${cr_kind}" != null ] || fail "the definition reports no kind"

# ---------------------------------------------------------------------------------------------------------------
shopt -s nullglob
fixtures=("${CHART_DIR}"/ci/*-values.yaml)
# The values the blueprint sandbox installs with are installed, Ready and deleted again like every ci fixture: the
# namespace they create must disappear with the composition.
[ -f "${CHART_DIR}/sandbox-values.yaml" ] && fixtures+=("${CHART_DIR}/sandbox-values.yaml")
[ "${#fixtures[@]}" -gt 0 ] || fail "no ${CHART_DIR}/ci/*-values.yaml: nothing to install"

# Every kind the cluster serves that can be listed, for the leftovers check at the end.
listable="$(k api-resources --verbs=list -o name | sort -u)"

for fixture in "${fixtures[@]}"; do
  base="$(basename "${fixture}" -values.yaml)"
  cr_ns="itest-${base}"
  cr_name="${base}"
  step "fixture ${base}"

  # What the chart renders for these values, as "kind namespace name" ("-" for a cluster-scoped object).
  expected="${work}/expected-${base}.txt"
  helm template "${chart_name}" "${src}" -f "${fixture}" --set "global.compositionId=itest" \
    | yq -N 'select(.kind) | [.kind, (.metadata.namespace // "-"), .metadata.name] | join(" ")' | sort -u > "${expected}"
  n_expected="$(wc -l < "${expected}" | tr -d ' ')"
  [ "${n_expected}" -gt 0 ] || fail "the render for ${base} is empty"
  echo "the chart renders ${n_expected} objects"

  k create namespace "${cr_ns}" --dry-run=client -o yaml | k apply -f -
  { printf 'apiVersion: %s\nkind: %s\nmetadata:\n  name: %s\n  namespace: %s\nspec:\n' "${cr_api}" "${cr_kind}" "${cr_name}" "${cr_ns}"
    sed 's/^/  /' "${fixture}"; } | k apply -f -
  k -n "${cr_ns}" wait "${cr_resource}/${cr_name}" --for=condition=Ready --timeout="${READY_TIMEOUT}s"

  comp="$(k -n "${cr_ns}" get "${cr_resource}/${cr_name}" -o json)"
  # Every child carries krateo.io/composition-id, which is the composition's own uid.
  comp_id="$(jq -r '.metadata.uid // empty' <<< "${comp}")"
  release="$(jq -r '.status.releaseName // empty' <<< "${comp}")"
  [ -n "${comp_id}" ] && [ -n "${release}" ] || fail "the composition has no uid or no status.releaseName"

  step "outputs of ${base}"
  n_managed="$(jq '.status.managed | length' <<< "${comp}")"
  if [ "${n_managed}" != "${n_expected}" ]; then
    fail "${base}: the composition lists ${n_managed} managed objects, the chart renders ${n_expected}"
  fi
  while read -r kind ns name; do
    kget "${kind}" "${ns}" "${name}" >/dev/null \
      || fail "${base}: ${kind} ${ns}/${name} is rendered by the chart and does not exist"
    echo "present: ${kind} ${ns}/${name}"
  done < "${expected}"

  # Fixtures that name `services` also prove what the groups can do on the real API server: the enabled kind is
  # allowed for editors and refused (403) for any other, nothing leaks to another namespace, viewers only read, and taking
  # the service away from the composition removes the rule in place (the same Role, not a new one).
  n_services="$(yq '.services // [] | length' "${fixture}")"
  if [ "${n_services}" -gt 0 ]; then
    step "services of ${base}"
    probe_ns="$(yq -r .namespace "${fixture}")"
    svc="$(yq -r '.services[0]' "${fixture}")"
    editors="$(yq -r '.groups.editors[0]' "${fixture}")"
    viewers="$(yq -r '.groups.viewers[0]' "${fixture}")"
    cr_group="${cr_api%%/*}"
    can() { k auth can-i "$1" "$2" -n "$3" --as svc-probe --as-group "$4" 2>/dev/null || true; }
    [ "$(can create "${svc}.${cr_group}" "${probe_ns}" "${editors}")" = yes ] || fail "${base}: an editor cannot create the enabled service ${svc}"
    [ "$(can delete "${svc}.${cr_group}" "${probe_ns}" "${editors}")" = yes ] || fail "${base}: an editor cannot delete the enabled service ${svc}"
    [ "$(can create "zzother.${cr_group}" "${probe_ns}" "${editors}")" = no ] || fail "${base}: an editor can create a service that is not enabled"
    [ "$(can create "${svc}.${cr_group}" kube-system "${editors}")" = no ] || fail "${base}: the enabled service leaked to another namespace"
    [ "$(can get "${svc}.${cr_group}" "${probe_ns}" "${viewers}")" = yes ] || fail "${base}: a viewer cannot read the enabled service"
    [ "$(can create "${svc}.${cr_group}" "${probe_ns}" "${viewers}")" = no ] || fail "${base}: a viewer can create the enabled service"
    # The real request path, not only the access review: an enabled kind is answered (200), any other is refused by the API server (403).
    ok_out="$(k get --raw "/apis/${cr_api}/namespaces/${probe_ns}/${svc}" --as svc-probe --as-group "${editors}" 2>&1)" \
      || fail "${base}: listing the enabled service as an editor was refused: ${ok_out}"
    if no_out="$(k get --raw "/apis/${cr_api}/namespaces/${probe_ns}/zzother" --as svc-probe --as-group "${editors}" 2>&1)"; then
      fail "${base}: a service that is not enabled was answered: ${no_out}"
    fi
    grep -qi forbidden <<< "${no_out}" || fail "${base}: a service that is not enabled was not refused with 403: ${no_out}"
    echo "ok: ${svc} allowed, zzother refused (403), kube-system refused, viewers read only"
    # Taking the service away: the rule goes, the Role stays the same object.
    role_uid="$(k -n "${probe_ns}" get role team-environment-editor -o jsonpath='{.metadata.uid}')"
    k -n "${cr_ns}" patch "${cr_resource}/${cr_name}" --type merge -p '{"spec":{"services":[]}}'
    deadline=$(( $(date +%s) + READY_TIMEOUT ))
    until [ "$(can create "${svc}.${cr_group}" "${probe_ns}" "${editors}")" = no ]; do
      [ "$(date +%s)" -lt "${deadline}" ] || fail "${base}: the service is still allowed after it was removed from the composition"
      sleep 3
    done
    [ "$(k -n "${probe_ns}" get role team-environment-editor -o jsonpath='{.metadata.uid}')" = "${role_uid}" ] \
      || fail "${base}: the Role was replaced, not updated in place"
    [ "$(can create "pods" "${probe_ns}" "${editors}")" = yes ] || fail "${base}: removing the service took away the editors' other rights"
    echo "ok: ${svc} taken away in place; the editors keep their other rights"
  fi

  step "delete ${base}"
  k -n "${cr_ns}" delete "${cr_resource}/${cr_name}" --timeout="${DELETE_TIMEOUT}s"
  # A cluster-scoped child (the Namespace) is deleted after the composition object is gone: wait for each object.
  deadline=$(( $(date +%s) + DELETE_TIMEOUT ))
  while read -r kind ns name; do
    while kget "${kind}" "${ns}" "${name}" >/dev/null 2>&1; do
      [ "$(date +%s)" -lt "${deadline}" ] || fail "${base}: ${kind} ${ns}/${name} still exists after the composition was deleted"
      sleep 3
    done
  done < "${expected}"

  step "nothing left of ${base}"
  left=""
  while read -r res; do
    out="$(k get "${res}" -A -l "krateo.io/composition-id=${comp_id}" -o name 2>/dev/null || true)"
    [ -z "${out}" ] || left="${left}${out}"$'\n'
  done <<< "${listable}"
  if [ -n "${left}" ]; then printf '%s' "${left}"; fail "${base}: objects labelled krateo.io/composition-id=${comp_id} are left"; fi
  # The release record helm keeps in the composition's namespace goes with it.
  if k -n "${cr_ns}" get secret -l owner=helm -o name 2>/dev/null | grep -q "sh.helm.release.v1.${release}."; then
    fail "${base}: the helm release record ${release} is left in ${cr_ns}"
  fi
  k delete namespace "${cr_ns}" --wait=true >/dev/null
  echo "ok: ${base}"
done

step "unregister"
k -n "${cd_ns}" delete "compositiondefinition/${cd_name}" --timeout="${DELETE_TIMEOUT}s"
printf '\nINSTALL TEST PASSED: %d fixture(s)\n' "${#fixtures[@]}"
