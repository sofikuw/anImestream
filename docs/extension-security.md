# Extension security

How installed JavaScript providers are contained, what the current boundary does
and does not stop, and what to change next. The file format itself is documented
in [`provider-repository-format.md`](provider-repository-format.md).

## What runs

A provider is a JavaScript file from a user-added HTTPS catalog. It runs in
QuickJS (`flutter_qjs_next`) inside the app process, one runtime per provider,
with `webApis: none`, XHR off, a 5-second synchronous deadline, a 64 MiB heap
cap and a 30-second outer deadline. There is no filesystem, no native binding,
no DOM, no timers and no module loader.

The only capability handed across the boundary is:

| Capability | Gate |
| --- | --- |
| `api.request({url, method?, headers?, body?})` | HTTPS on port 443 only, exact `allowedHosts` entry, no IP literals, no redirects, 1 MiB request and response caps, 12 calls per invocation, `Host`/`Content-Length`/`Authorization` blocked, `Set-Cookie` stripped, no shared cookie jar |
| Return values (search hits, streams, chapters, pages) | Schema-checked in Dart; media URLs now pass `ProviderMediaPolicy` |

Media URLs are not fetched through `api.request`. The native player opens stream
URLs and the reader/downloader fetches page images, because media normally lives
on CDNs the manifest does not list. That path is still extension input and is
constrained separately.

## History: why not Dart providers

Upstream's provider repository (`frostnova721/provins`) is a catalog of `.dart`
files: an `index.json` with `name`, `version`, `icon`, `identifier` and
`supportDownloads`, plus `lib/providers/<identifier>/<identifier>.dart` that
imports `package:provins/classes.dart`, `package:http` and `package:html`.

The app used to compile that source at runtime with `dart_eval` and bridge
`http.get`/`http.post`, the HTML parser, and `package:provins/util.dart`
(`getVal`, `storeVal`, `anilistSearch`). That path was removed upstream in
`5c6c311` (May 2025) and the `d4rt` attempt after it in `224187e`; the fork
deleted its client for that format rather than leave it unwired.

It was removed because it was never a security boundary:

- `dart_eval` interprets the source over the host's real object graph. A bridge
  that returns a live `http.Response`, `Document`, or account object hands the
  provider real methods, not data.
- `getVal`/`storeVal` was app-wide persistent storage shared by every provider.
- `anilistSearch` reached the signed-in account, which is the user's identity,
  not the provider's data.
- There was no host allowlist, no response cap, and no memory or time budget
  beyond whatever the interpreter enforced.

Do not revive it as a plugin mechanism. If Dart ever has to run untrusted code,
that needs an OS process boundary — a separate `isolatedProcess` service or a
companion app — not an in-process interpreter. Until then, JavaScript with
QuickJS and the capability bridge above is the boundary.

If upstream revives `provins` as the catalog for the plugin system, it has to
converge on this format rather than the `index.json` above: per-provider
`entrypoint`, `entrypointSha256`, `allowedHosts`, `contentTypes`, and the signed
envelope described under [Open risks](#1-catalogs-are-unsigned--the-root-of-trust-is-the-url).
`icon` must stop being an arbitrary remote URL the app loads.

## Boundary today

| Control | Where |
| --- | --- |
| Catalog/source size caps, HTTPS-only, no redirects, public-DNS hosts | `providerCatalogService.dart` |
| Manifest field validation, exact host list, relative entrypoint | `providerRepository.dart` |
| SHA-256 of the downloaded source | `providerCatalogService._verifiedCode` |
| SHA-256 re-checked before the source is evaluated | `providerDetails.verifySourceIntegrity` |
| Egress allowlist, header validation, response caps | `javascript_provider_http.dart` |
| DNS answers vetted **and** the socket pinned to a vetted address | `provider_http_client.dart` |
| Stream/page URL and header policy | `provider_media_policy.dart` |
| Updates only from the installing repository, strictly newer version | `providerCatalogService.update` |
| Install lands disabled; enabling shows a consent dialog | `plugin.dart` |

## Fixed in this change

1. **DNS rebinding on the egress guard (was high).** The guard resolved the
   hostname, checked every answer, and then let `SecureSocket.startConnect`
   resolve the name *again*. A hostile resolver could answer public, then
   private, and the request landed on loopback or the LAN. The client now
   connects to the vetted `InternetAddress` and upgrades that socket with
   `SecureSocket.secure(socket, host: ...)`, so SNI and certificate validation
   still use the hostname but the peer is the pinned address.
2. **Media URLs bypassed the allowlist entirely (was high).** A stream or page
   URL could be `file://`, `data:`, `http://127.0.0.1/…` or a LAN name, and the
   player/downloader would fetch it. `ProviderMediaPolicy` now requires
   `http(s)` on a public DNS hostname, and re-validates at the downloader,
   which is also the place a tampered on-disk manifest would enter.
3. **Stream headers were not checked for CR/LF (was medium).** The anime path
   copied `customHeaders` verbatim into the player request, which is a request
   splitting primitive. Both stream and page headers now go through one
   validator with a control-character and framing-header blocklist.
4. **Provider code was never re-checked after install (was medium).** The
   recorded SHA-256 is now verified before evaluation, so a corrupted record or
   a provider record swapped in local storage is refused rather than executed
   under an installed provider's identity. This is corruption detection, not
   authenticity: a local attacker who can rewrite both `code` and
   `sourceSha256` is out of scope.

## Open risks

### 1. Catalogs are unsigned — the root of trust is the URL

`entrypointSha256` is declared by the same untrusted document that declares the
code. Anyone who can write the catalog (or the GitHub repo behind it) ships
arbitrary JavaScript to every user who added that URL. HTTPS and a hash prove
integrity in transit, not authorship.

**Fix: signed catalogs (schema v2).**

```json
{
  "schemaVersion": 2,
  "keyId": "ed25519:AbCd…",
  "issuedAt": "2026-12-12T00:00:00Z",
  "expiresAt": "2027-06-12T00:00:00Z",
  "providers": [ … unchanged v1 entries … ],
  "signature": "base64(ed25519(canonical_json of everything above except signature))"
}
```

- Canonicalise with sorted keys, no insignificant whitespace, UTF-8.
- Pin the public key on first add (trust on first use) and show its fingerprint
  in the repository row, so a changed key is visible before it is trusted.
- Accept key rotation only through a rotation statement signed by the old key;
  otherwise require the user to re-add the repository.
- Reject `expiresAt` in the past so a stale, vulnerable catalog stops working.
- Optional per-provider `publisher` + signature lets a catalog host third-party
  providers it cannot itself inject code for.
- Needs an Ed25519 implementation (`package:cryptography` or `pointycastle`);
  `package:crypto` has no asymmetric signatures.

### 2. No revocation

After a malicious or compromised provider ships, there is no way to tell
existing installs to stop. Add a signed `revoked: [{identifier, version, reason}]`
list to the catalog, checked on refresh and at load, that disables matching
installs and surfaces a notice. Keep it independent of the code signature so a
revocation cannot be forged by a repository that does not control the key.

### 3. Media hosts are unconstrained and resolved twice

URLs now have to look like public DNS names, but a name can still resolve to a
private address at play time (the player resolves it again), and any public host
is acceptable. Add `mediaHosts` to the manifest, require it for providers that
return streams or pages, and check against it in `ProviderMediaPolicy`. For
images, fetch through the pinned client and hand the decoder bytes instead of a
URL; that closes the resolution gap for the reader. Video cannot be pinned
without proxying every byte, so it stays a documented residual risk.

### 4. `sendMessage` is a global in provider code

Provider JavaScript can call `sendMessage(channel, …)` for any channel the
engine registered. Today only `animestream_provider_http` exists, so this is
harmless. It becomes a privilege-escalation path the moment a convenient
`animestream_download` or `animestream_toast` channel is registered on the same
runtime. Rule to keep: a provider runtime gets capability channels only, each
one scoped to that provider, and never an app-wide action channel.

### 5. Unbounded number of live runtimes

Each enabled provider holds its own 64 MiB heap. Enabling many providers (or
opening the source picker repeatedly) multiplies that. Cap live contexts (for
example 3, LRU) and dispose the least recently used one; `ProviderPlugin`
already has the dispose plumbing.

### 6. Android permission surface

The merged manifest requests `MANAGE_EXTERNAL_STORAGE`,
`REQUEST_INSTALL_PACKAGES`, `WRITE_SETTINGS` and legacy external storage. None
of these are reachable from JavaScript, but they define the blast radius of any
future escape or native bug. The store flavour disables the in-app updater, so
it can drop `REQUEST_INSTALL_PACKAGES`; downloads can use scoped storage instead
of `MANAGE_EXTERNAL_STORAGE`. Do this in a store-only manifest overlay rather
than the shared one.

### 7. Decoder attack surface

Provider bytes reach the platform image and video decoders. That surface is
native and outside the QuickJS restrictions; only OS updates and process
sandboxing mitigate it. Prefer platform-decoded formats and avoid handing raw
container bytes to bundled native parsers.

## What a reviewer should not claim

The runtime is defence in depth, not an OS sandbox. A QuickJS or native-code
vulnerability is out of scope for every control above. The consent dialog and
`docs/provider-repository-format.md` already say this; keep them honest when
adding capabilities.
