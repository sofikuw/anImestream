import 'package:animestream/core/anime/providers/providerRepository.dart';

/// Validation for URLs and headers an extension hands back to the app.
///
/// The `api.request` bridge ([JavaScriptProviderHttp]) is allowlisted, size
/// capped and HTTPS-only. Stream URLs and manga page URLs do not cross that
/// bridge: the native player and the downloader fetch them directly, because
/// media usually lives on CDNs that are not in the provider's `allowedHosts`.
///
/// That direct path is still extension-controlled input, so it gets its own
/// floor: an `http(s)` URL on a public DNS hostname, never a literal address,
/// `localhost`, or a local-only name. Without it an extension could aim the
/// player or downloader at `file://`, at loopback, or at the device's LAN and
/// use response timing as a network probe.
///
/// This cannot stop a hostname that resolves to a private address (the player
/// resolves it again). Closing that needs resolution-and-pin at fetch time;
/// see `docs/extension-security.md`.
class ProviderMediaPolicy {
  const ProviderMediaPolicy._();

  static const int maxUrlLength = 4096;
  static const int maxHeaderCount = 32;
  static const int maxHeaderBytes = 8 * 1024;

  /// Hop-by-hop and framing headers. A media URL must not be able to rewrite
  /// the request the app is about to send.
  static const Set<String> _blockedHeaders = <String>{
    'connection',
    'content-length',
    'host',
    'proxy-authorization',
    'te',
    'trailer',
    'transfer-encoding',
    'upgrade',
  };

  static final RegExp _headerName = RegExp(r"^[!#$%&'*+\-.^_`|~0-9a-zA-Z]+$");
  static final RegExp _controlCharacters = RegExp(r'[\x00-\x1f\x7f]');

  /// Returns [raw] unchanged when it is a public `http(s)` URL.
  ///
  /// [field] only names the input in the thrown [FormatException] so a broken
  /// extension reports which of its outputs was rejected.
  static String requireRemoteUrl(Object? raw, String field) {
    if (raw is! String ||
        raw.isEmpty ||
        raw.length > maxUrlLength ||
        raw.trim() != raw ||
        _controlCharacters.hasMatch(raw)) {
      throw FormatException('$field must be a clean http(s) URL.');
    }
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.port == 0 ||
        uri.host.startsWith('[') ||
        !ProviderRepository.isPublicDnsHost(uri.host)) {
      throw FormatException(
        '$field must be an http(s) URL on a public DNS hostname.',
      );
    }
    return raw;
  }

  /// Returns a copy of [raw] without unsafe entries, or `null` when empty.
  ///
  /// Rejects non-string values, control characters (which would be request
  /// splitting), framing headers, and anything past the count or size cap.
  static Map<String, String>? sanitizeHeaders(Object? raw, String field) {
    if (raw == null) return null;
    if (raw is! Map) {
      throw FormatException('$field must be an object.');
    }
    if (raw.length > maxHeaderCount) {
      throw FormatException('$field has too many entries.');
    }
    final headers = <String, String>{};
    var encodedSize = 0;
    for (final entry in raw.entries) {
      if (entry.key is! String || entry.value is! String) {
        throw FormatException('$field names and values must be strings.');
      }
      final name = entry.key as String;
      final value = entry.value as String;
      if (!_headerName.hasMatch(name) ||
          _controlCharacters.hasMatch(value) ||
          _blockedHeaders.contains(name.toLowerCase())) {
        throw FormatException('$field contains a header that is not permitted.');
      }
      encodedSize += name.length + value.length;
      if (encodedSize > maxHeaderBytes) {
        throw FormatException('$field exceeds the header size limit.');
      }
      headers[name] = value;
    }
    return headers.isEmpty ? null : headers;
  }
}
