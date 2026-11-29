# Releasing Konfigurator

Since H.9 (2026-11-25) the pipeline is the shared Stakater one. Versions come from git
tags; CI never commits to `master`.

## What happens on its own

| Trigger | Workflow | Result |
|---|---|---|
| PR to `master` | `pull_request.yml` (ours) | `make verify codegen-check vulncheck helm-lint mutation-check`, kind e2e, image build (not pushed) |
| Merge to `master` that changes code (not only `charts/**`, `docs/**`, `examples/**`, `*.md`) | `push.yml` → shared `push_container.yaml@v0.0.226` | next patch tag computed from existing tags (`v0.1.40` → `v0.1.41`), image `ghcr.io/stakater/konfigurator:<tag>` pushed, tag pushed. One run at a time |
| Tag `v*` pushed | `release.yml` | GitHub Release for the tag |
| `charts/konfigurator/Chart.yaml` changes on `master`, or a manual run | `release-helm.yml` | chart published to **`oci://ghcr.io/stakater/charts/konfigurator`** (primary, the org standard) and to `https://stakater.github.io/stakater-charts` (kept for existing installs) |

## Releasing a new operator version to chart users

1. Merge the code. `push.yml` publishes image `vX.Y.Z` and the git tag `vX.Y.Z`.
2. Open a PR that bumps the chart to that image: `make bump-chart VERSION=X.Y.Z`. **VERSION has
   no leading `v`**; the target adds it to `image.tag` and refuses anything but `X.Y.Z`. It sets
   `Chart.yaml` `version`/`appVersion` and `values.yaml` `image.tag`. Add the `CHANGELOG.md`
   section in the same PR.
3. Merge. `release-helm.yml` publishes chart `X.Y.Z` to both registries. Because the PR only
   touches `charts/**` and `*.md`, `push.yml` does **not** run, so no unused image is minted.

A chart bump can skip operator versions, and a chart-only fix bumps the chart alone.
`[skip-ci]` in a commit message skips `push.yml`.

## If a run fails

- **`push.yml`**: re-run the failed job from the Actions tab. If the image was pushed but the tag
  was not, the re-run computes the same tag and overwrites the same image, which is safe.
- **`release-helm.yml`**: run it manually (*Actions → Release Helm Chart → Run workflow* on
  `master`); no `Chart.yaml` change is needed. A rejected push to `stakater-charts` usually means
  another repo published at the same moment: re-run.
- **`release.yml`**: re-run; it only creates the GitHub Release for an existing tag.

## Known limits

- **Image is `linux/amd64` only.** The shared `push_container.yaml` sets no `platforms:`.
  The Dockerfile cross-compiles via `TARGETARCH`, so a `PLATFORMS` input upstream in
  `stakater/.github` is all that is missing (follow-up H.9.1).
- `push.yml` pins the shared workflow to a **release tag** (`@v0.0.226`), as other callers of
  `push_container.yaml` do; bump it by PR. The actions *inside* it are upstream's (`@vN` tags).
- In `release.yml` and `release-helm.yml` every action is pinned to a commit SHA. `pull_request.yml`
  still uses `@vN` tags for first-party actions (S8, remaining).
- Helm is pinned to `v3.22.1` in both `pull_request.yml` and `release-helm.yml`, so the release lint
  matches the PR lint. `helm-gh-pages` packages with its own Helm.
- Secrets used: `GHCR_TOKEN` (image push), `PUBLISH_TOKEN` (git tag, gh-pages chart repo push),
  `STAKATER_DELIVERY_SLACK_WEBHOOK`. The OCI chart push uses `GITHUB_TOKEN` with
  `packages: write`, as Reloader does. Rotating a secret means checking all three workflows.
- The OCI chart is not yet signed. Reloader signs with cosign (`id-token: write`); that is a
  follow-up (H.9.2) once the first OCI publish is seen working.
- The gh-pages repo is the legacy path. Drop it only after a deprecation note in `CHANGELOG.md`
  and a release or two with the OCI reference in the README.

## Why not OLM

`stakater/.github`'s `operator_*` workflows always build an OLM bundle and catalog and
publish the chart to an OCI registry. Konfigurator has no bundle and its users install
from the gh-pages chart repo, so that family was rejected (H.9 decision (b),
2026-11-25). If the team adopts OLM later, switching is a separate story.
