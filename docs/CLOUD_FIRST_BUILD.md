# Cloud-first build (GitHub Actions only)

Issue: #6905 (split from #6727)

## Purpose

The Flutter Web build artifact must be reproducible with GitHub
Actions alone, even when the local development machine has no
resources left. No step of the build may depend on a local file, a
local tool installation, or a repository secret.

## The cloud build workflow

Workflow: `.github/workflows/cloud-build.yml` (`Cloud Build`)

What it does, in order:

1. Checks out exactly one commit (`actions/checkout`).
2. Installs Flutter `3.38.x` inside the runner via the repository's
   own composite action `.github/actions/setup-flutter-sdk`.
3. Restores the pub cache and runs `flutter pub get` from
   `pubspec.lock`.
4. Runs the static contract test
   `python scripts/cloud_build_workflow_test.py`, which pins the
   cloud-only properties of the workflow (GitHub-hosted runner, no
   secrets, no local paths, read-only token, no deploy step).
5. Builds the artifact with a secret-free define set:

   ```bash
   flutter build web --release --pwa-strategy=none \
     --build-name "$BUILD_NAME" \
     --build-number "$BUILD_NUMBER" \
     --dart-define=ENVIRONMENT=cloud-build \
     --dart-define=LANDING_GOOGLE_LOGIN_ENABLED=true \
     --dart-define=APP_VERSION=$BUILD_NAME \
     --dart-define=BUILD_NUMBER=$BUILD_NUMBER
   ```

   `BUILD_NAME` defaults to the `pubspec.yaml` version and
   `BUILD_NUMBER` defaults to the GitHub run number; both can be
   given as `workflow_dispatch` inputs.
6. Verifies that `build/web` contains `index.html`,
   `main.dart.js`, `flutter.js` and `manifest.json`, and writes
   `build/web/version.json` (version, build number, commit SHA).
7. Writes `build/web/SHA256SUMS.txt`, a SHA-256 manifest of every
   file in the artifact, so two runs of the same commit can be
   compared file by file.
8. Uploads the whole `build/web` directory as the Actions artifact
   `cloud-build-web-<commit sha>` (`if-no-files-found: error`,
   retained 14 days).

## How to reproduce a build

1. Open **Actions → Cloud Build → Run workflow** on the target
   branch or commit.
2. Optionally set the build name / build number inputs.
3. Download the `cloud-build-web-<commit sha>` artifact from the
   finished run.
4. Compare `SHA256SUMS.txt` inside the artifact with a second run
   of the same commit to confirm reproducibility.

The workflow also runs on pull requests that change the workflow
itself, its contract test, this document, or `pubspec.yaml` /
`pubspec.lock`, so a broken cloud build is caught before merge.

## Boundaries

- This workflow **never deploys**. Production deployment, including
  its secret-bearing defines, font optimisation, OGP generation,
  SEO prerendering and the Firebase Hosting deploy, stays in
  `.github/workflows/deploy-prod.yml`.
- This workflow **requires no secrets** and grants the job only
  `contents: read`.
- CI (`ci.yml`) keeps its existing PR build; the cloud build is the
  standalone, deploy-free reproduction path, not a replacement for
  the production pipeline.
