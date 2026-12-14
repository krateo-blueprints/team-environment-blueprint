#!/usr/bin/env bash
# Copies helm/team-environment to a directory with the CHART_VERSION placeholder stamped as the release stamps it
# (Chart.yaml and compositiondefinition.yaml), and prints the directory. Helm refuses the placeholder as a version,
# so every local check runs on the stamped copy. Usage: hack/stamp.sh [version]   (default 0.0.0)
set -euo pipefail
src="$(cd "$(dirname "$0")/.." && pwd)/helm/team-environment"
out="$(mktemp -d)/team-environment"
cp -R "$src" "$out"
sed -i.bak "s/CHART_VERSION/${1:-0.0.0}/g" "$out/Chart.yaml" "$out/compositiondefinition.yaml"
rm -f "$out"/*.bak
echo "$out"
