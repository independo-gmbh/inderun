# Releases & Publishing

IndeRun releases are fully automated with [semantic-release](https://semantic-release.gitbook.io/).
Versioning, changelog, GitHub releases, git tags, and package publishing are driven by
[Conventional Commits](https://www.conventionalcommits.org/) — **do not bump versions by hand.**

## What gets published

A single repository-wide version is applied to every artifact on each release.

| Channel | Artifacts | Registry |
| --- | --- | --- |
| npm | `@independo/inderun-contracts`, `@independo/inderun-route-core-wasm`, `@independo/inderun-web` | npmjs.com (public, provenance) |
| Swift Package Manager | `IndeRun` (products: `IndeRunContracts`, `IndeRun`, `IndeRunCore`, `IndeRunAppleProviders`, `IndeRunOpenAIProviders`, `IndeRunNeuralSpeech`, `IndeRunCoreAIProviders`) | git tag `vX.Y.Z` on this repo |
| Maven Central | `app.independo.inderun:inderun-contracts` / `-core` / `-kotlin` / `-mlkit-providers` / `-openai-providers` / `-onnx-providers` / `-system-speech-providers` / `-neural-speech` | Maven Central (Sonatype Central Portal) |

**Published separately:** `@independo/capacitor-inderun`. CocoaPods is being deprecated and
Capacitor 8 defaults to SwiftPM, and a repo can only expose one SwiftPM package at its root
(already the IndeRun Swift SDK here). The Capacitor bridge therefore lives in its own,
SwiftPM-only repository — [independo-gmbh/capacitor-inderun](https://github.com/independo-gmbh/capacitor-inderun) —
which runs its own release pipeline and consumes the artifacts published here.

The Apple ONNX Runtime adapter (`IndeRunOnnxProviders`) is published separately for the same reason: a repo exposes
one SwiftPM package, and the root package must have no external dependencies
([ADR 026](./architecture/decisions/026-swift-onnx-package-isolation.md)). It lives in
[independo-gmbh/inderun-onnx-swift](https://github.com/independo-gmbh/inderun-onnx-swift), with its own semver
starting at 0.1.0 and a dependency on inderun through `.upToNextMinor`. It has no release yet: no tag until the
upstream ONNX Runtime SwiftPM package resolves again and its tests pass.

## Branch strategy

- `main` — stable releases (`X.Y.Z`).
- `dev` — prereleases (`X.Y.Z-rc.N`, npm dist-tag `dev`; not published to Maven Central). Use `dev` to smoke-test the pipeline
  before a stable cut. Releases up to `v0.3.2-dev.1` used a `-dev.N` suffix instead.
- After a stable release, `main` is automatically back-merged into `dev`.

Why `rc` and not `dev`: Maven Central has no dist-tags, so on Maven the version string is the
only prerelease marker. Maven's version ordering and Dependabot's Maven/Gradle updater treat
only `alpha`, `beta`, `milestone`, `rc`, and `snapshot` as prerelease qualifiers. An unknown
qualifier such as `dev` sorts *after* the release (`0.3.1-dev.5` > `0.3.1`), so Dependabot
offered `-dev.N` builds to consumers on stable versions. `-rc.N` sorts below its release in
Maven, Gradle, Dependabot, npm, and SwiftPM alike.

> ⚠️ **Before the first stable release:** `main` must actually contain the implementation.
> The codebase currently lives on `dev`; merge `dev → main` before expecting the `Release`
> workflow to publish a stable `v0.1.0`. Prereleases from `dev` work immediately.

## How a release runs

1. Commits land on `main`/`dev` using Conventional Commits.
2. `.github/workflows/release.yml` runs `pnpm generate` first so the generated Kotlin contract
   remains Spotless-formatted, then builds the workspace (including the Rust→WASM bindings) and
   runs `npx semantic-release`.
3. semantic-release computes the next version from the commits and:
   - runs `scripts/set-version.mjs <version>` to write the version into the three npm
     `package.json` files and `android/gradle.properties` (`inderunVersion`);
   - writes `CHANGELOG.md`;
   - publishes the npm packages via `scripts/release-publish.mjs` (`pnpm pack` rewrites the
     `workspace:^` links, then `npm publish <tarball> --provenance` uses OIDC Trusted
     Publishing — no `NPM_TOKEN`);
   - commits the version/changelog files, tags `vX.Y.Z`, and creates the GitHub release.
4. The published GitHub release triggers `.github/workflows/maven-publish.yml`, which runs
   `./gradlew publishToMavenCentral` for the library modules — **stable releases only**. Maven
   Central limits each organization's monthly file and release count, and publishing every
   `-rc.N` used up that allowance and blocked a stable release (#338). Prereleases therefore
   exist on npm and SwiftPM but not on Maven Central; the Capacitor bridge builds an Android
   release candidate against `./gradlew publishToMavenLocal` with `-PinderunLocal`. A manual
   `workflow_dispatch` still publishes any ref it is given. The version it publishes comes from
   the tag, passed as `-PinderunVersion`: on a prerelease semantic-release does not commit the version bump (step 3
   writes it to the working tree only), so `android/gradle.properties` at an `-rc.N` tag still
   holds the previous stable version and must not be trusted as the publish version.
5. Swift consumers use the new git tag directly — no separate publish step. Because the tag is
   the distribution channel, the release job is gated on a `Verify Apple artifact` job that
   checks the committed route-core XCFramework against its provenance manifest before anything
   is tagged (see [ci.md](./ci.md)).

## Versioning (Conventional Commits)

`feat:` → minor, `fix:` → patch. Chore/docs/refactor/test/build/ci/perf/style all produce a
patch (see `release.config.js` for the exact `releaseRules`).

`feat:` is reserved for changes to the SDK itself: the packages, contracts, engines, providers and
bridges. Changes to the website (`website/`, inderun.dev, its docs pipeline and its deploy) are
`chore(website):`, never `feat:`, so a site change never announces an SDK feature in the release
notes. The same applies to a pull request's title, because a squash merge uses it as the commit
message. Commits scoped `website` cut no release at all: the last rule in `release.config.js` is
`{ scope: "website", release: false }`, and it must stay last, because the analyzer applies the
matching rules in order and only a later rule overrides the `chore` patch.

`BREAKING CHANGE:` (or `!`) → **minor while the project is pre-1.0**, not major. 0.x is where
"the surface is still moving" is expressed; letting a `!` commit cut `1.0.0` automatically
would announce a stability guarantee the project has not made yet. Commits still carry `!` and
`BREAKING CHANGE:` footers, so the GitHub release notes and CHANGELOG still call the break out
under its own heading — only the version arithmetic differs. Cutting 1.0.0 is therefore a
deliberate act: flip `{ breaking: true, release: "minor" }` back to `"major"` in
`release.config.js` as part of that release.

### Footer order in a commit message

`BREAKING CHANGE:` must be the **last** footer, with nothing after it. Trailers
(`Co-Authored-By`, `Claude-Session`, `Signed-off-by`) and issue references
(`Closes #123`) go above it.

semantic-release's parser reads everything after `BREAKING CHANGE:` as part of that
note and prints it verbatim under the release's ⚠ heading. It does not stop at the
next trailer, so a trailer placed below the footer is published as if it were part
of the breaking-change description — `v0.3.0-dev.9`'s iOS entry carries two of them
for exactly that reason, while the two sibling commits that put the footer last came
out clean.

`.gitmessage` at the repository root is a template encoding this order. It is not
active by default, since git keeps `commit.template` in local config:

```sh
git config commit.template .gitmessage
```

One trade to know about: GitHub only attributes a `Co-authored-by` trailer when it
sits in the message's final paragraph, so on a breaking commit the co-author is
recorded in the message but not shown as a commit author in the GitHub UI. That is
why the reordering is scoped to breaking commits only — they are the rare case, and
on them readable release notes are worth more than the avatar.

## Consuming the packages

**npm**

```sh
pnpm add @independo/inderun-web   # pulls in contracts + route-core-wasm
```

**Swift Package Manager**

```swift
.package(url: "https://github.com/independo-gmbh/inderun.git", from: "0.1.0")
```

**Gradle (Maven Central)** — `latest.release` resolves to the newest version; pin a version for reproducible builds:

```kotlin
implementation("app.independo.inderun:inderun-kotlin:latest.release")
```

Gradle assigns every non-SNAPSHOT Maven version the `release` status, so `latest.release` can
also resolve to an `-rc.N` prerelease when one is newer than the latest stable release on Maven
Central. Prereleases up to `0.7.0-rc.2` were published there; later ones are not.

## Compatibility matrix

Core releases one version across npm, the SwiftPM tag and Maven Central. The Capacitor bridge
([independo-gmbh/capacitor-inderun](https://github.com/independo-gmbh/capacitor-inderun)) is versioned separately and
pins one core version on all three of its platforms. Versions as published on npm:

| Core (npm, SwiftPM tag, Maven) | `@independo/capacitor-inderun` | Speech through the bridge |
| --- | --- | --- |
| 0.7.x (0.7.0 is stable) | 1.5.x | Yes, with speech controls (rate, pitch, playback volume; ADR 025). Contract 1.1 only |
| 0.6.x | 1.4.x | Yes. iOS ONNX (text and neural voices) is opt-in through `IndeRunCapacitorOnnx` |
| 0.5.x | 1.3.x | Yes: `speak()`, `generateSpeech()` and `listVoices()` |
| 0.4.0 | 1.2.x | No: 0.4 has no speech API |
| 0.3.3 | 1.1.x | No |
| 0.2.x | 1.0.x | No |

`inderun-onnx-swift` (Apple ONNX Runtime) is versioned separately from core and pins core with `.upToNextMinor`, so a
core minor release that changes the `@_spi(IndeRunRuntimeSupport)` surface needs a matching release of it:

| Core | `inderun-onnx-swift` |
| --- | --- |
| 0.6.x | 0.1.x (unreleased; blocked while the upstream ONNX Runtime SwiftPM package is unavailable) |

Minimum platform versions are in the [README](../README.md#minimum-system-requirements). Update this table whenever a
bridge release moves its core pin.

What an Android app's build needs to depend on the Maven artifacts (compileSdk, AGP, Gradle, Kotlin Gradle plugin) is
in [Host requirements](../android/README.md#host-requirements); core 0.2.2 to 0.4.0 and 0.5.0-rc.1 to rc.17 also
need compileSdk 37 and AGP 9.1.0 or higher.

## Per-platform capabilities for release notes

Release notes name what a platform does not support. For 0.5:

| Capability | Web | iOS / macOS | Android | Capacitor |
| --- | --- | --- | --- | --- |
| `generateText()` / `streamText()` | Yes | Yes | Yes | Yes |
| `speak()` (playback, `cancel()`) | Yes, `web_system_speech` | Yes, `apple_system_speech` | Yes, `android_system_speech` | Yes, as the platform below it |
| `generateSpeech()` (retrievable `audio/wav`) | **No**: playback only | Yes | Yes | Yes on iOS and Android (`audio/wav`); **refused** in the browser |
| `listVoices()` / `prepare()` | Yes | Yes | Yes | Yes |
| `local_required` speech | **Refused**: no evidence speech stays on device | Yes | Yes, voices without the network flag | As each platform below it: refused in the browser, honoured on iOS and Android |
| `timing.firstAudioMs` | Where the browser sends word boundaries | Yes | Where the engine sends word ranges | As the platform below it |

What has actually been run on which device is in [verification/system-speech.md](./verification/system-speech.md); a
release note claims only what is recorded there. The Capacitor column rests on the plugin's published API and a simulator, emulator and headless-browser smoke run; physical-device records for the bridge are still owed.

## Release smoke check

Before promoting a prerelease to stable, install what was published, not the workspace, into a scratch project and run
the speech quick start from the [README](../README.md#speaking-text) on each platform:

1. **npm:** in an empty Vite project, `pnpm add @independo/inderun-web@<version>`, register `systemSpeech: {}`, call
   `speak()` from a click, then `cancel()`. Expect `stop`, then `cancelled`.
2. **SwiftPM:** in a new iOS app, add the package with `exact: "<version>"`, register `AppleSystemSpeechProvider()`,
   and run `speak()` and `generateSpeech()` on a simulator. Expect an `audio/wav` artifact you can read and dispose.
3. **Maven Central:** in a new Android app, add `app.independo.inderun:inderun-kotlin:<version>` and
   `inderun-system-speech-providers:<version>`, register `AndroidSystemSpeechProvider(context)`, and run the same two
   calls on an emulator.
4. **Capacitor:** install the published bridge into the plugin's example app, or the
   [local-first starter](https://github.com/independo-gmbh/capacitor-inderun/tree/v1.5.0/examples/local-first-starter),
   and run `speak()` with `cancel()` and `generateSpeech()` on an iOS simulator, an Android emulator and a browser.

Record each result, with the version, in [verification/system-speech.md](./verification/system-speech.md).

## Registry configuration requirements (one-time setup)

- **npm** — the `@independo` org must own the three package names, each configured for
  **Trusted Publishing (OIDC)**: publisher = GitHub Actions, repo `independo-gmbh/inderun`,
  workflow `release.yml`. Trusted Publishing can only be configured after a package name
  exists, so pre-create the (empty) names.
- **Maven Central** — register the `app.independo.inderun` namespace on the Sonatype Central
  Portal and verify domain ownership (DNS TXT on `independo.app`). Generate a GPG key and
  publish it to a keyserver. Add GitHub secrets: `MAVEN_CENTRAL_USERNAME`,
  `MAVEN_CENTRAL_PASSWORD` (Central Portal token), `SIGNING_KEY` (armored private key),
  `SIGNING_PASSWORD`.
- **GitHub** — semantic-release pushes the version/changelog commit + tag to `main` and
  back-merges `main → dev`. The default `GITHUB_TOKEN` cannot push to a branch that requires
  PRs, so add a **`GH_TOKEN`** secret (a fine-grained PAT or GitHub App token with
  `contents: write`) — `release.yml` uses it and falls back to `GITHUB_TOKEN` if unset. Add
  that identity to the **branch-protection bypass** list on `main` and `dev`. Create the `dev`
  branch. The keyserver upload for the GPG public key can be flaky over plain HKP — prefer
  `hkps://` (port 443) or the keyserver web upload form.

## Rollback procedures

- **npm** — you cannot re-publish the same version. Fix forward with a new patch. Within npm's
  72-hour window a mistaken version can be unpublished (`npm unpublish <pkg>@<version>`);
  otherwise deprecate it (`npm deprecate <pkg>@<version> "message"`).
- **Maven Central** — artifacts are **immutable and cannot be removed** once released. Fix
  forward with a new version. If a broken upload is still in the Portal staging state (not yet
  released), it can be dropped there.
- **Swift** — delete the bad git tag and GitHub release (`git push --delete origin vX.Y.Z`) and
  cut a new tag. Consumers pinned to a range move to the next good version.
- **GitHub release / changelog** — since semantic-release commits and tags, a bad release is
  best corrected by a follow-up release rather than history rewrites on `main`.
