# Should the fork adopt Eira for providers?

Upstream is building [`eira-lang`](https://github.com/frostnova721/eira-lang) (a
Rust compiler and bytecode VM) and [`eira_dart`](https://github.com/frostnova721/eira_dart)
(FFI bindings) and plans to revive `provins` with providers written in Eira. The
question is whether this fork should follow.

**Decision: not yet.** Keep the JavaScript runtime. Revisit only when the gate
below is met, and treat the provider *contract* (manifest, capability bridge,
JSON shapes) as the stable part either way.

## Why not now

| Area | JavaScript today | Eira today |
| --- | --- | --- |
| Isolation | QuickJS context, `webApis: none`, no XHR, no timers, no filesystem | Bytecode VM in the app process; no capability model yet |
| Execution limit | Native 5 s interrupt + 30 s outer deadline | `execute()` is an unbounded `loop {}`; no fuel or step counter |
| Memory limit | 64 MiB QuickJS heap | No heap cap; only per-`Deck`/`Vault` capacity types |
| Blocking | Engine timeout interrupts synchronous loops | `cast()` runs synchronously on the calling isolate |
| Host API | One JSON `request()` capability, HTTPS allowlist | `registerSync`/`registerDeferred` exist and are the right seam, but nothing scopes them |
| Filesystem | None | `tether` imports from paths; native spells come from a host-supplied registry |
| Maturity | Shipped, 5 test suites, documented limits | 0.1.0, known VM panics, syntax still changing |
| Build | Dart only | Rust cross-compile for `aarch64-linux-android` and `aarch64-apple-ios`, plus Flutter native assets |
| Ecosystem | Huge; Tachiyomi-style sources can be shimmed | Zero providers, zero authors, no packages |

Two specifics matter for this fork:

1. **The iOS job bypasses Flutter's build.** `.github/workflows/build-ios.yml`
   runs `flutter build ios --debug --simulator` and then calls `xcodebuild`
   directly for the release bundle. A `hooks`/`code_assets` dependency is built
   by Flutter's native-assets step, which that path never runs. Eira would need
   the iOS job reworked before the first build, not after.
2. **This is the third runtime rewrite.** `dart_eval` was removed upstream in
   `5c6c311`, then `d4rt` in `224187e`, each time resetting the provider
   ecosystem. Adopting attempt three before it has limits means paying that cost
   again if it changes.

There is a real upside: bytecode with no `eval`, no prototypes, no DOM and a
Rust memory-safe core is a smaller attack surface than QuickJS, and a
purpose-built VM is easier to meter than a general engine. That is exactly why
the gate is about *metering and capabilities*, not about the language.

## Adoption gate

Adopt when all of these are true and covered by tests in `eira-lang`:

1. **Fuel.** A per-invocation instruction budget and a wall-clock deadline
   enforced inside the VM loop, not by an outer `Future.timeout`.
2. **Heap accounting.** A cap on VM values, decks, strings and frames, enforced
   at allocation, with a typed error instead of a panic.
3. **Capability-only host API.** No filesystem, no ambient imports, no
   `tether` outside host-provided modules, and native spells only from an
   explicit registry the host supplies. A provider must not be able to name a
   host function it was not granted.
4. **Async without blocking.** Host calls that suspend the VM, with cancellation,
   and a way to run a provider off the UI isolate.
5. **Stable ABI.** Versioned host/runtime contract, so a provider compiled for
   one runtime version does not silently misbehave on another.
6. **Conformance.** One fixture provider executed in both runtimes must produce
   byte-identical JSON, and limit tests must show infinite loop, allocation
   bomb, and deep recursion all terminate with a typed error.
7. **CI build proof.** Both `aarch64-linux-android` and `aarch64-apple-ios`
   artifacts built in CI, linked through the real Flutter iOS build path.

Until then, the manifest and capability bridge stay as they are. If the gate is
met, an Eira adapter can sit behind the same provider boundary without changing
`provider-repository-format.md`, and the media/egress policy applies unchanged.

## What to ask upstream for

- Publish the host ABI and the native-spell registry *before* the provider
  format. Capabilities are the contract; syntax is not.
- Keep `provins` compatible with the v1 manifest (or add a documented
  converter): `entrypoint`, `entrypointSha256`, `allowedHosts`, `contentTypes`,
  plus the signed envelope in `extension-security.md`.
- Say explicitly whether Eira providers are expected to run untrusted code from
  a catalog. If yes, fuel and heap limits are release blockers, not follow-ups.
