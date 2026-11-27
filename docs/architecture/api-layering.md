# Public API Layering

This document defines which parts of the IndeRun SDKs are public API, who each part is for, and how the
layers relate. It is the baseline for the familiar text facade, model profiles, and execution provenance, and for
every later capability (such as `text_to_speech`) that has to fit the same shape.

It stays at the level of concepts and public names. Exact signatures live in code, and the request mapping is pinned
by shared fixtures rather than restated here.

## Status

| Part | Status |
| --- | --- |
| Layer definitions and compatibility contract | Specified (this document) |
| Model profiles | Implemented on Web, iOS/macOS, and Android |
| Execution provenance | Implemented on Web, iOS/macOS, and Android |
| Primary text API (`generateText` / `streamText`) | Implemented on Web, iOS/macOS, and Android; translation pinned by `contracts/fixtures/facade/text-generation.json` |
| Primary speech API (`speak` / `generateSpeech` / `listVoices`) | Implemented on Web, iOS/macOS, and Android; translation pinned by `contracts/fixtures/facade/speech.json` |
| Package surface along these layers | Web: application and provider-authoring entry points (below); Swift and Kotlin: split by module |

## Layers

IndeRun exposes three public layers and keeps one internal layer.

| Layer | Who it is for | What it contains | Stability |
| --- | --- | --- | --- |
| **Primary** | Application developers | `generateText()` / `streamText()`, `speak()` / `generateSpeech()` / `listVoices()`, model profile names, the compact `execution` policy | Public; the default path in documentation |
| **Advanced** | Applications that need full control | `IndeRun.run()` / `stream()` / `checkCapabilities()` / `readArtifact()` / `disposeArtifact()`, `TaskRequest`, `TaskResult`, `TaskOutput`, `MediaArtifact`, `StreamEvent`, `StreamTerminalOutcome`, `IndeRunError`, `ExecutionProvenance` | Public; the canonical execution contract |
| **Provider authoring** | Provider and host integrators | `ProviderAdapter` and its streaming variant, `ProviderDescriptor`, dynamic capabilities, `HostServices` and its services, `ProviderRegistry` | Public; changes are called out in release notes |
| **Internal** | The engine itself | `Router`, the route planner bindings (`WasmRoutePlanner`, `SharedRoutePlanner`, `SharedCoreRoutePlanner`), planner input and plan types, `EventGate` | No compatibility promise; not exported on Web |

The primary layer is a translation layer, not an engine. Every primary call compiles to exactly one canonical
`TaskRequest` and calls `run()` or `stream()` on the `IndeRunApi` surface. Routing, fallback, cancellation, credential
resolution, telemetry (a local hook; nothing is sent to Independo), and error normalization happen once, in the engine, for both layers. A call through the
facade and the equivalent direct call produce the same canonical outcome.

Because the facade is written against the generated `IndeRunApi` interface rather than the concrete engine class,
anything that implements that interface — including a bridge such as Capacitor — gets the facade without
reimplementing it.

The advanced layer stays public and documented. Developers reach for it when they need the canonical request shape
itself: building requests programmatically, inspecting the full stream event sequence, reading capability snapshots,
or targeting a future task kind before the facade covers it.

## Primary Text API

The Web SDK is the reference developer experience. Swift and Kotlin expose the same concepts in their own idiom
(extension methods on `IndeRunApi`) rather than identical syntax.

- `generateText(inderun, options)` returns the text, finish reason, usage when reported, the run id, and the
  execution provenance. It is not cancellable, for the same reason `run()` is not: Mode 1 has no cancellation channel.
  Use `streamText()` when cancellation matters.
- `streamText(inderun, options)` returns a text-only view of the stream, the full canonical event sequence, a promise
  (or the platform equivalent) of the final result, and `cancel()`. The canonical terminal guarantees apply unchanged:
  exactly one ending, nothing after it, cancellation is an ending rather than an error.

Options cover the common case and nothing else:

The option types split by what a call can honour ([ADR 025](./decisions/025-speech-controls.md)): `SpeechOptions` holds
the common fields (`text`, `locale`, `localeMatch`, `voice`, `controls` and the shared execution fields),
`SpeakOptions` adds `playback` (volume, never the device volume), and `GenerateSpeechOptions` adds `mediaTypes` and
`destinationRef`. A control is `{ value, requirement }` with `requirement` defaulting to `preferred`; the result's
`speech.controls` reports each as applied or not applied with a reason. Bridges that take raw JSON validate it with
`RawTaskRequestValidation.issues(_:)` on Swift and `rawTaskRequestIssues(JSONObject)` on Kotlin.

| Facade option | Canonical `TaskRequest` field |
| --- | --- |
| `prompt` | `prompt` |
| `messages` | `messages` |
| `system` | a leading `system` message; a request with `system` always uses the `messages` form |
| `model` | `modelProfile`; omitted means `"auto"` |
| `maxOutputTokens`, `temperature`, `topP`, `stop`, `seed` | `generation.*` |
| `execution.privacy`, `execution.cloud`, `execution.timeoutMs` | `constraints.*` |
| `execution.optimizeFor` | `preferences.optimizeFor` |
| `authContextRef`, `telemetry` | passed through unchanged |

The `execution` object reuses the canonical enum values (`local_required`, `cloud_allowed`, `latency`, …) rather
than inventing a second vocabulary, so moving a call between the layers never changes what a constraint means.
Fallback has no separate switch: whether a run may fall back to the cloud is exactly what `privacy` and `cloud`
already decide.

## Primary Speech API

[ADR 018](./decisions/018-speech-application-api.md) records the decisions; this section is the map.

- `speak(inderun, options)` plays text through the device. It compiles to `stream()` with `playback` delivery and
  returns a handle with `runId`, `result` and `cancel()`. Stopping is an ending, not an error: `result` resolves with
  `finishReason: "cancelled"`. The application gets a completion and never any bytes.
- `generateSpeech(inderun, options)` synthesizes retrievable audio. It compiles to `run()` with `artifact` delivery,
  has no audible effect, and returns a `MediaArtifact` to read with `readArtifact()` and release with
  `disposeArtifact()`. It is not cancellable, like `generateText()`.
- `listVoices(inderun, options)` reads `checkCapabilities()` and returns every voice registered providers offer right
  now, each with `id`, `name`, traits and `providerId`. `listVoices` takes `includeControls` (each voice then carries
  `controls`, one `SpeechVoiceControl` per control and delivery with `available`, `reason` and `range`; a voice whose
  provider declares no controls gets `controls: []`, so empty means none, never unknown, and provider-instance
  controls are not listed) and `includeUnavailable` (also list voices that cannot speak now, with `available: false`;
  a contradictory declaration reads `reason: "contradictory declaration"`). An entry also carries `locales` (every tag
  the voice speaks), `kind` (`platform` or `model`, from whether the provider names a model; the neural speech family
  is the first `model` kind) and `model`. Pass an entry as `voice` to speak with it (`asSpeechVoice()` on Swift and
  Kotlin). An id is opaque and scoped to its provider and device; ADR 018 section 3 sets the fallback rules.

Playback and retrievable audio are separate capabilities. A provider that can only play is refused for
`generateSpeech()` by routing, and the two are never substituted for one another.

| Facade option | Canonical `TaskRequest` field |
| --- | --- |
| `text`, `locale`, `localeMatch`, `voice`, `controls` | `speech.*` |
| `playback` (`speak` only) | `delivery.playback` |
| `mediaTypes`, `destinationRef` (`generateSpeech` only) | `delivery.*` |
| `model`, `execution`, `authContextRef`, `telemetry`, `requestId` | as in the text API |

## Preparation

`prepare()` makes registered providers ready ahead of a run. It is optional: the first run of a task prepares that task
once, and leaves `cold` items alone because a cold run warms itself. An explicit early call is what makes a first call
fast. A provider's download starts only under `autoDownload` at registration or `allowDownload` on the call. Readiness
reads through `readiness` on `checkCapabilities()` and `listVoices()`. See
[ADR 019](./decisions/019-prepare-and-readiness.md).

## Lifecycle and ownership

Whoever constructs a resource closes it. An engine closes only what it built or was explicitly handed
to own; it never closes something an application supplied, such as a neural speech runtime shared by
several engines.

- **Engine `close()`** (Web `close(): Promise<void>`, Swift `close() async`, Kotlin `suspend fun close()`)
  stops the engine accepting work, cancels in-flight streams and prepares, waits for them and for
  in-flight `run()` calls, disposes engine-owned artifacts, and closes the providers the engine
  constructed itself (today only the Web factory `createIndeRunWeb` constructs providers). It is
  idempotent: a concurrent or repeated call returns once the first has finished. After close, new work
  fails with `Unavailable` / `engine_closed`, except that `checkCapabilities()` and `listVoices()` return an
  empty list (the Swift signature cannot throw) and `disposeArtifact` does nothing.
- **Mode 1 runs are awaited, not cancelled.** Mode 1 has no cancel path, so close waits for a running
  `run()` to settle; provider timeouts keep that wait finite.
- **Provider `close()`** exists where a provider can build a resource itself: the Web `NeuralSpeechWebProvider` and
  `OnnxRuntimeWebProvider`, Swift's `NeuralSpeechProvider` returned by `makeCoreAINeuralSpeechProvider`, and the ONNX
  text providers built with their default runtime (Swift `OnnxRuntimeAppleProvider` without a `runtime`, from the separate `inderun-onnx-swift` package, Kotlin
  `AndroidOnnxRuntimeProvider(context, …)`). It closes
  only that built runtime and leaves an injected one to its creator. The application registered the provider, so
  the application calls it once no engine routes to the provider any more. `createIndeRunWeb` is the exception: it
  built its providers, so its engine closes them.
- **Runtime `close()`** is optional on a neural speech runtime and is the application's call. After it,
  the runtime reports itself unavailable, so routing falls back, and a synthesis that already
  committed ends with a terminal `Unavailable` error rather than a cancellation.
- **Error codes.** Calls on a closed engine fail with `Unavailable` and `details.code`
  `engine_closed`; use of a closed runtime fails with `Unavailable` and `details.code`
  `runtime_closed`. `disposeArtifact` on a closed engine does nothing.

## Model Profiles

Model selection is a property of configuration, not of call sites. App code names *what kind* of model it wants; the
engine setup decides *which* concrete models and providers can serve it.

- A **target** is one registered provider instance bound to exactly one model. A local provider is one target. A cloud
  provider configured with several models registers one target per model.
- A **profile** is an application-defined name mapped to an ordered list of target ids, given when the engine is
  constructed (for example `fast` and `smart`).
- **`"auto"`** is the built-in profile: every registered target, ranked exactly as routing ranks them without a
  profile. It is the default, so an application that never configures a profile never sees one.
- A request names a profile and nothing else. Raw model ids and provider ids are never accepted in a request, so
  swapping a provider, renaming a model, or adding a cloud fallback is a configuration change, not a code change.

A profile is an allow-list and an order. Targets outside the profile are rejected with an inspectable reason code
(`not_in_model_profile`), exactly like any other routing rejection. Placement constraints keep their dominance: a
`local_required` request never reaches a cloud target because a profile lists one, and `local_preferred` still tries
local targets in the profile first. The profile order ranks targets within a placement tier.

An unknown profile name is a request validation failure, reported before any provider is probed.

There is deliberately no global model registry and no per-request model override. IndeRun does not catalog models;
each provider declares the one model it is bound to, and the application decides which of those it considers
interchangeable.

## Execution Provenance

Every completed result, every terminal stream outcome, and every normalized error can carry an `ExecutionProvenance`
record: which target ran, its declared locality, the configured and provider-reported model, whether fallback
happened, and why other candidates were skipped. It is the normalized answer to "what actually happened", so that
applications and bridges never need telemetry or provider-id parsing to show it. See
[architecture.md](./architecture.md#execution-provenance) for what it proves and what it does not.

## Compatibility With Familiar Ecosystems

- **Vercel AI SDK.** A future IndeRun provider package maps `inderun("smart")` to the `smart` profile and
  `inderun("auto")` to `"auto"`. AI SDK provider options map onto the `execution` object. The provider package
  compiles to the canonical path like the facade does; it is not a second engine.
- **OpenAI- and OpenRouter-style request shapes.** The facade borrows their vocabulary (`prompt`, `messages`,
  `system`, `model`, `maxOutputTokens`, `temperature`, `topP`, `stop`, `seed`) so existing code reads naturally. The
  one deliberate difference: `model` names an IndeRun profile, never a vendor model id. OpenRouter is a cloud
  target configured through the OpenAI-compatible provider, not a replacement for IndeRun routing.
- Features those ecosystems have and IndeRun does not (tools, structured output, images, embeddings) fail clearly in
  adapters rather than being silently dropped.

## Future Capabilities

New task kinds extend the canonical layer first, because routing needs the task. The primary layer then gains a
capability-specific entry point for the task that follows the same rules: one canonical request per call, the same
`execution` object, the same profile mechanism (a profile can list text or speech targets), and the same provenance.
Nothing about the layering assumes chat-completion semantics.

[ADR 016](./decisions/016-modality-extensible-task-contracts.md) fixes how the canonical contract grows for
`text_to_speech`: task, modalities, interaction mode, output delivery and execution policy are separate axes; each
task owns one payload object in an otherwise shared envelope; and the change stays additive within schema version
1.0. The advanced layer's `TaskResult` and terminal outcome carry a task-generic `TaskOutput` (`text`, `playback` or
`artifact`); the primary text API reads its text and keeps returning a non-optional string. An artifact output is
a reference, and its bytes are read through `readArtifact()` and released with `disposeArtifact()` on the same
`IndeRunApi` ([ADR 017](./decisions/017-media-artifacts.md)), so a bridge carries ids, never media. The primary layer
covers speech with the entry points above.

## Package Entry Points

Each layer has one import surface per SDK, so the layer a symbol belongs to is visible at the import site.

- **Web.** `@independo/inderun-web` is the application entry point: the primary layer (`generateText`, `streamText`,
  `speak`, `generateSpeech`, `listVoices`, `toTaskRequest`, `toSpeechRequest`, `createIndeRunWeb`, model profiles) and the advanced layer (`IndeRun`, `IndeRunApi`, the
  contract types, `IndeRunException`, `toIndeRunException`, telemetry). `@independo/inderun-web/provider` is the
  provider-authoring entry point: the provider contract types, `ProviderRegistry`, the host-service interfaces and
  their browser implementations, and the `create*` error constructors. Provider adapters keep their own subpaths
  (`/openai`, `/onnx`, `/system-model`, `/system-speech`, `/neural-speech`). `StreamRun` and `ProviderCapabilitySnapshot` appear in both entry points
  because the advanced API returns them. The internal layer is not exported. The package declares
  `"sideEffects": false` (no module acts on import, which `src/side-effects.test.ts` checks), so a bundler keeps only
  what an app uses: the primary functions alone, over an `IndeRunApi` such as a bridge's, bundle without the engine or
  the WASM route planner.
- **Swift and Kotlin** split along module boundaries: `IndeRunSwift` / `inderun-kotlin` carry the primary and
  advanced layers, `IndeRunCore` / `inderun-core` the provider-authoring layer, and the provider modules one family
  each. The planner bindings are module-internal. `Router`, `RouteSelection` and `EventGate` are still `public` in
  the core modules, because the engine in the SDK module uses them across the module boundary; they belong to the
  internal layer all the same and carry no compatibility promise.

The [migration guide](../migration.md) lists what moved when the Web entry points were split.

## Non-Goals

Mode 3 sessions, speech-to-text, realtime voice, tools and agents, a hosted gateway, a model marketplace, and broad
provider expansion are outside this layering decision; text-to-speech is specified separately in ADR 016. The layering leaves room for them; it
does not specify them.
