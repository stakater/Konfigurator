#!/usr/bin/env bash
# Tests for the release tooling (PR #171 review): run by `make helm-lint`, so CI enforces it.
#
# 1. The chart pulls the image CI actually publishes (ghcr.io/stakater/konfigurator),
#    at the tag that matches the chart's appVersion. e2e overrides image.repository,
#    so without this check a chart pointing at a stale registry passes every other gate.
# 2. `make bump-chart` rejects a missing VERSION and a leading "v", and is idempotent.
#    It runs on a throwaway copy of the chart (CHART_DIR), never on the real one.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "✖ $*" >&2; exit 1; }
KUBE=--kube-version=1.30.0

echo "▶ chart image matches what CI publishes"
app=$(sed -n 's/^appVersion:[[:space:]]*//p' charts/konfigurator/Chart.yaml)
[ -n "$app" ] || fail "Chart.yaml has no appVersion"
img=$(helm template charts/konfigurator $KUBE | sed -n 's/^[[:space:]]*image:[[:space:]]*"\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' | head -1)
want="ghcr.io/stakater/konfigurator:v$app"
[ "$img" = "$want" ] || fail "chart renders image '$img', want '$want'"
echo "  ✓ $img"

echo "▶ bump-chart input validation"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cp -R charts/konfigurator "$tmp/chart"
bump() { make -s bump-chart CHART_DIR="$tmp/chart" "$@" >/dev/null 2>&1; }

bump && fail "bump-chart without VERSION must fail"
echo "  ✓ rejects missing VERSION"
bump VERSION=v9.9.9 && fail "bump-chart VERSION=v9.9.9 must fail (no leading v)"
echo "  ✓ rejects leading v"
bump VERSION=9.9 && fail "bump-chart VERSION=9.9 must fail (not X.Y.Z)"
echo "  ✓ rejects non-semver"

bump VERSION=9.9.9 || fail "bump-chart VERSION=9.9.9 must succeed"
grep -qx 'version:  9.9.9' "$tmp/chart/Chart.yaml" || fail "version not set"
grep -qx 'appVersion:  9.9.9' "$tmp/chart/Chart.yaml" || fail "appVersion not set"
grep -qx '  tag:  v9.9.9' "$tmp/chart/values.yaml" || fail "image.tag not set to v9.9.9"
cp "$tmp/chart/Chart.yaml" "$tmp/once"
bump VERSION=9.9.9 || fail "second run must succeed"
cmp -s "$tmp/chart/Chart.yaml" "$tmp/once" || fail "bump-chart is not idempotent"
ls "$tmp"/chart/*.bak >/dev/null 2>&1 && fail "bump-chart left .bak files"
echo "  ✓ sets version, appVersion, image.tag; idempotent; no .bak"

echo "✔ release tooling OK"
