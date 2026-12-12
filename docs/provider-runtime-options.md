# Provider runtime options

Eira is one candidate for running third-party provider code. This page compares
it with the realistic alternatives so a runtime swap is a decision, not a
rewrite. See [`eira-evaluation.md`](eira-evaluation.md) for the Eira-specific
gate.

## The constraints that do the filtering

1. **iOS has no JIT for third-party apps.** Anything that only performs well
   with a JIT (LuaJIT, Cranelift, Wasmtime's default backend) runs in interpreter
   mode there or not at all. That rules out most "fast" options.
2. **All ABIs, from source.** F-Droid builds `arm64-v8a`, `armeabi-v7a` and
   `x86_64` offline with no prebuilt binaries. Anything fetched as a `.so` or a
   static lib at build time fails review.
3. **Fuel, heap and stack must be settable by the host.** A wall-clock timeout
   around a synchronous interpreter does not interrupt a `while(true)` loop; the
   limit has to be inside the engine.
4. **No ambient capabilities.** The provider must be unable to name a syscall,
   file, socket or host function it was not granted.

## Comparison

| Runtime | Language | iOS arm64 | armv7 / x86_64 | Execution limit | Heap cap | Source build | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **QuickJS** (current) | JS | yes, vendored C | yes | `JS_SetInterruptHandler` + exec timeout | `JS_SetMemoryLimit` | yes | 61k lines of C, 10 years of CVE/counter-CVE. Shipped here today |
| **Luau** | Lua | needs FFI glue | needs FFI glue | interrupt callback | `lua_setmemcat`-style limit | yes (C++) | Roblox's Lua fork, built specifically for untrusted user code at scale; no JIT |
| **wasmi / wasm3** | any → wasm | needs FFI glue | needs FFI glue | deterministic fuel metering | linear-memory cap | yes (Rust/C) | The strongest capability model: a module has no syscalls at all, only host imports |
| **Rhai** | Rust-like | pure Rust, trivial | yes | `set_max_operations` + `set_max_expr_depths` | bounded types | yes (Rust) | Deterministic instruction budget, no C. Niche syntax, zero provider authors |
| **Rune / Koto** | Rust-like | pure Rust | yes | step budget | — | yes (Rust) | Same trade as Rhai, smaller ecosystems |
| **Duktape** | JS (ES5) | needs glue | needs glue | `DUK_USE_EXEC_TIMEOUT_CHECK` | heap pool | yes (C) | Compact, but ES5-only; modern provider code uses `async`/`fetch` |
| **JavaScriptCore** | JS | system framework | no system copy on Android | SPI-only (`JSContextRefPrivate.h`) | none | n/a | Free on iOS, private API for the one thing we need, absent on Android |
| **dart_eval / d4rt** | Dart | yes | yes | no | no | yes | Not a sandbox: interprets over the live host object graph |
| **Eira** | Eira | unsupported | unsupported | no | no | no (fetched `.so`) | 0.1.0; compiler + VM are ~4.2k lines total |

## Reading the table

**QuickJS stays the default.** It is the only row that is already shipping on
both platforms with a heap cap, a stack cap, an in-engine interrupt and an
isolate boundary. Switching engines is a downgrade in delivered capability until
a candidate matches all four.

**WASM is the strongest security story, and the worst authoring story.** A wasm
module cannot open a socket, read a file or call a function that was not passed
in as an import — the capability model is the instruction set, not an allowlist
bolted on top. Fuel metering is deterministic, so a provider costs the same
every run. The cost: providers are written in Rust/C/AssemblyScript and compiled,
so an author needs a toolchain, and we would ship a runtime crate plus a host
linker. It also makes the artifact naturally signable — a `.wasm` is bytecode,
and a hash over it cannot be re-edited into different code, unlike JS source.

**Luau is the best middle ground if JS has to go.** It is a smaller language than
JavaScript, has no prototype chain to corrupt, no `eval`, and is the only runtime
here with a decade of production experience executing adversarial user scripts
(Roblox). Interpreter-only, so iOS is fine. It needs `mlua`'s `luau` feature or
the upstream Luau C++ sources vendored, i.e. new FFI work.

**Pure Rust (Rhai, Rune, Koto) buys build simplicity, not much else.** No NDK or
Xcode edge cases, no vendored C, and Rhai's operation counter is a genuinely
better resource model than a wall-clock interrupt. But the syntax is unfamiliar
to everyone writing providers today, and there is no existing ecosystem to port
from.

**Dart is not an option.** `dart_eval`/`d4rt` ran provider source over the host's
real object graph with bridges to `http`, the DOM and the signed-in account; that
was removed upstream twice (`5c6c311`, `224187e`) for good reason. Dart isolates
do not help either: they share the process, have no capability model, and can be
escaped by any bug in the boundary. On iOS there is no way to spawn an isolated
OS process either, which is the only Dart-adjacent design that would actually
work.

## The tier that beats all of them

Most providers do the same three things: build a URL, select nodes, map to JSON.
That does not need a language. A declarative descriptor — request templates, CSS
selectors, JSONPath, simple transforms — covers the majority of providers with an
attack surface of "a data format", not "an interpreter":

```json
{
  "search": {
    "url": "https://example.test/search?q={query}&page={page}",
    "items": ".result .item",
    "fields": { "title": "h3@text", "url": "a@href", "image": "img@src" }
  }
}
```

Keep the JS tier for the providers that genuinely need control flow — token
decryption, signing, multi-step redirects — and mark them as such in the
manifest. That way the sandbox is only loaded for the small share of providers
that need it, and the common case cannot execute code at all.

## Decision

1. Keep QuickJS as the execution engine; do not swap languages before the Eira
   gate is met by whatever candidate replaces it.
2. Add the **declarative tier** first. It removes the need to run code for most
   providers, which is a larger security win than any engine change.
3. If a bytecode runtime is added later, prefer **WASM** (capability-perfect,
   signable artifact) or **Luau** (smaller language, proven on adversarial
   input). Both sit behind the same `JavaScriptExecutionEngine`-shaped interface,
   so `provider-repository-format.md` does not change.
4. Never run Dart or any other in-process interpreter over untrusted source.
