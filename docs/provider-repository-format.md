# JavaScript provider repository format (v1)

Manage Providers accepts JavaScript **anime and manga** providers. A repository URL must be HTTPS and return a JSON object shaped like this:

```json
{
  "schemaVersion": 1,
  "providers": [
    {
      "manifestVersion": 1,
      "name": "Example Anime",
      "identifier": "example-anime",
      "version": "1.0.0",
      "scriptType": "javascript",
      "contentTypes": ["anime"],
      "entrypoint": "providers/example-anime.js",
      "entrypointSha256": "replace-with-the-lowercase-sha256-of-the-file",
      "allowedHosts": ["api.example.org"],
      "supportDownloads": false
    }
  ]
}
```

`entrypoint` is resolved relative to the catalog URL and must stay on the same HTTPS hostname. The SHA-256 is calculated over the exact downloaded JavaScript bytes. Provider identifiers are unique within a catalog; versions use `major.minor.patch` numeric format. `allowedHosts` is an explicit list of exact DNS hostnames—wildcards, IP literals, and local hostnames are rejected. At connection time, every DNS answer must be a globally routable IP, and the HTTP client pins the socket to a checked address while still validating the HTTPS certificate against the hostname.

Anime provider code exports an object with `search`, `getAnimeEpisodeLink`, and `getStreams` functions, plus `getDownloadSources` when `supportDownloads` is true. Manga provider code exports `getChapters` and `getPages`. Each function receives `(input, api)` and may be async. The only network capability is `api.request({url, method?, headers?, body?})`; it is HTTPS-only and limited to the manifest's exact `allowedHosts`. Direct `fetch`, XHR, timers, filesystem access, native APIs, credentials, and app cookies are not exposed. See the adapter documentation in `lib/core/anime/providers/javascriptAnimeProvider.dart` for the result fields.

Stream and page URLs returned by a provider are opened by the native player and downloader rather than `api.request`, so they are checked separately: `http(s)` only, public DNS hostname only (no IP literals, `localhost`, or local-only names), and headers pass a CR/LF and framing-header blocklist. Hostnames that resolve to a private address at fetch time are not blocked; see [`extension-security.md`](extension-security.md) for that residual risk and the signed-catalog proposal.

Catalog responses are capped at 1 MiB, provider source files at 256 KiB, and provider HTTP responses at 1 MiB. Each repository transfer has a 15-second total deadline; a provider's async invocation has a 30-second outer deadline.

New installs start disabled. Enabling a provider is a separate user action. The runtime limits synchronous JavaScript to five seconds per evaluation and 64 MiB of JavaScript heap; awaited provider work and each HTTP request also have deadlines and size limits.

These controls are defense-in-depth, not OS-process isolation: QuickJS runs in the app process, and a native runtime vulnerability is outside the JavaScript API restrictions. The digest detects code/catalog mismatches; it is **not** a publisher signature. HTTPS and a hash do not prove that a repository is trustworthy. Only add repositories whose publisher you trust. Updates are accepted only from the repository the provider was installed from, and older/equal versions are not applied.


## Supported extensions only

This is the only extension format anImestream runs. Tachiyomi, MangaYomi,
Aniyomi and Mihon extensions are Kotlin APKs; they need the Android
`DexClassLoader` and their own extension API classes, which the JavaScript-only
runtime cannot provide. There is no bridge for them.
