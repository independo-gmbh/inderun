# ADR 026 — Swift ONNX package isolation

## Status

Accepted, 2026-12-14. Recorded for issue #313. It changes where the Apple ONNX members of the
[ONNX Runtime family](../onnx-runtime-provider-family.md) and the
[neural speech family](../neural-speech-provider-family.md) are packaged; it does not change their contracts.

## Context

`IndeRunOnnxProviders` was one product of the root `Package.swift`, and it depended on
`microsoft/onnxruntime-swift-package-manager` and on `swift-transformers`. The first of these has returned 404 since
2026-11-17, and it was still 404 on 2026-12-14. SwiftPM resolves the whole dependency graph of a package, not only the
products an app links, so the root package failed to resolve for every consumer, including the ones that never touch
ONNX.

The same dependency had already shaped the SDK in two other ways. Its requirements raised the platform floor of the
whole package to iOS 16 / macOS 14, and its binary targets (`download.onnxruntime.ai`) were blocked from Dependabot
(see [ci.md](../../ci.md)).

Owner decision, 2026-12-14: isolate at package level. No mirror, no fork and no self-built ONNX Runtime; Microsoft's
official package stays the upstream dependency of the opt-in package.

## Decision

### 1. A separate repository holds the ONNX adapters

[`independo-gmbh/inderun-onnx-swift`](https://github.com/independo-gmbh/inderun-onnx-swift) holds the
`IndeRunOnnxProviders` product and module, under the same name, so an app's imports do not change. It carries:

- the ONNX Runtime and `swift-transformers` dependencies;
- the Apple ONNX text provider, `OnnxRuntimeAppleProvider` (id `local.onnx.genai.apple`);
- the ONNX neural speech runtime, `OnnxNeuralSpeechRuntime`.

It has its own semver, starting at 0.1.0, and depends on inderun with `.upToNextMinor`. It is not released yet: there is
no tag until the upstream package resolves again and its tests pass. Status today: blocked upstream.

A repository exposes one SwiftPM package at its root, so the new package needs its own repository, the same reason the
Capacitor bridge has one ([release.md](../../release.md)).

### 2. The root package has no external dependencies

From inderun 0.6.0 the root package declares no package dependencies. The platform floor stays iOS 16 / macOS 14: it
now matches the route-core XCFrameworks rather than the ONNX dependencies. CI guards the rule: the `Swift` workflow
fails when `swift package show-dependencies` lists anything ([ci.md](../../ci.md)).

### 3. A support surface for runtimes outside the package

The ONNX neural speech runtime composes the Articulino pipeline, which lives in `IndeRunNeuralSpeech`. To let a runtime
shipped in another repository do that without making its helpers app API, `IndeRunNeuralSpeech` exposes them under
`@_spi(IndeRunRuntimeSupport)`: the lifecycle helper, the composed stream, the memory refusal, the `runtimeClosed`
error and the package file-name check. They are not application API.

The SPI is a contract with the packages that import it. Changing it is breaking for them, so a change counts as a
minor (pre-1.0 breaking) change of inderun, and `inderun-onnx-swift`'s `.upToNextMinor` requirement is what makes that
safe: it moves only when its maintainers move it.

### 4. Scope

Android and Web are unchanged: ONNX Runtime still ships there as `inderun-onnx-providers` and
`@independo/inderun-web/onnx`. The iOS demo app no longer includes ONNX. The Capacitor bridge drops ONNX on iOS and
gets a native registration hook in its next minor release, capacitor-inderun 1.4.0; this ADR does not define it.

## Alternatives considered

- **SwiftPM package traits.** A trait could keep the ONNX dependency out of a default build. It does not hold up:
  resolution fails when a package is reached both with and without the trait, Xcode cannot override a package's default
  traits, and the Capacitor CLI generates the app's manifest, so the bridge's consumers cannot set one.
- **Separate products in the same root manifest.** This is what existed. SwiftPM still resolves every dependency the
  manifest declares, whichever product an app links, so the outage reached everyone.
- **Mirroring or vendoring the pinned revision.** Rejected by the owner (see Context): no mirror, fork or self-built
  ONNX Runtime.

## Consequences

- Resolving the core package no longer depends on any third party. An upstream outage of ONNX Runtime now affects only
  apps that opt in to the ONNX package.
- An Apple app that used `IndeRunOnnxProviders` adds a second package dependency and keeps its imports
  ([migration.md](../../migration.md)). Until the new package is released and upstream resolves again, Apple ONNX is not
  installable; Android and Web ONNX are unaffected.
- A change that touches both the neural speech pipeline and the ONNX runtime is a pair of pull requests, one per
  repository, and the SPI above is the only seam between them. The ONNX package's CI is what tests that pairing.
- The ONNX Apple provider and runtime are tested in the new repository, not by `swift test` here. Benchmark numbers in
  [neural-speech-provider-family.md](../neural-speech-provider-family.md) that cite an ONNX Runtime package version
  remain valid records of what was measured.
- The release process gains a second Swift package with its own version line, so the compatibility table in
  [release.md](../../release.md) has a row for it.
