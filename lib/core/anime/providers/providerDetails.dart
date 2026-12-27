// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'dart:convert';

import 'package:animestream/core/anime/providers/provinsSdk.dart';
import 'package:crypto/crypto.dart';

class ProviderDetails {
  final String name;
  final String identifier;
  final String version;
  final int minApiVersion;
  final String? changelog;
  final String? icon;
  final String? code;
  final bool supportDownloads;
  final String scriptType;
  final List<String> allowedHosts;
  final bool enabled;
  final String? repositoryUrl;
  final String? sourceSha256;

  bool get isJavaScript => scriptType.toLowerCase() == 'javascript';

  bool get isProvins => scriptType.toLowerCase() == 'eira';

  String? get compatibilityIssue {
    if (!isProvins) return null;
    if (minApiVersion < 1) return 'Invalid Provins API requirement.';
    if (minApiVersion > provinsApiVersion) {
      return 'Requires Provins API $minApiVersion. Update anImestream to use this version.';
    }
    return null;
  }

  /// Catalog-declared adult flag. Hidden from source pickers unless NSFW mode
  /// is on; it never disables or uninstalls the provider by itself.
  final bool nsfw;

  /// Content types this provider serves: "anime" and/or "manga".
  ///
  /// Defaults to ["anime"] so records written before this field existed -- and
  /// the built-in Dart providers -- keep behaving as anime-only.
  final List<String> contentTypes;

  ProviderDetails({
    required this.name,
    required this.identifier,
    required this.version,
    this.minApiVersion = 1,
    this.changelog,
    this.icon,
    this.code,
    this.supportDownloads = false,
    this.scriptType = 'dart',
    List<String> allowedHosts = const <String>[],
    this.enabled = true,
    this.repositoryUrl,
    this.sourceSha256,
    this.nsfw = false,
    List<String> contentTypes = const <String>['anime'],
  })  : allowedHosts = List<String>.unmodifiable(allowedHosts),
        contentTypes = List<String>.unmodifiable(contentTypes);

  ProviderDetails copyWith({
    String? name,
    String? identifier,
    String? version,
    int? minApiVersion,
    String? changelog,
    String? icon,
    String? code,
    bool? supportDownloads,
    String? scriptType,
    List<String>? allowedHosts,
    bool? enabled,
    String? repositoryUrl,
    String? sourceSha256,
    bool? nsfw,
    List<String>? contentTypes,
  }) {
    return ProviderDetails(
      name: name ?? this.name,
      identifier: identifier ?? this.identifier,
      version: version ?? this.version,
      minApiVersion: minApiVersion ?? this.minApiVersion,
      changelog: changelog ?? this.changelog,
      icon: icon ?? this.icon,
      code: code ?? this.code,
      supportDownloads: supportDownloads ?? this.supportDownloads,
      scriptType: scriptType ?? this.scriptType,
      allowedHosts: allowedHosts ?? this.allowedHosts,
      enabled: enabled ?? this.enabled,
      repositoryUrl: repositoryUrl ?? this.repositoryUrl,
      sourceSha256: sourceSha256 ?? this.sourceSha256,
      nsfw: nsfw ?? this.nsfw,
      contentTypes: contentTypes ?? this.contentTypes,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'name': name,
      'identifier': identifier,
      'version': version,
      'minApiVersion': minApiVersion,
      'changelog': changelog,
      'icon': icon,
      'code': code,
      'supportDownloads': supportDownloads,
      'scriptType': scriptType,
      'allowedHosts': allowedHosts,
      'enabled': enabled,
      'repositoryUrl': repositoryUrl,
      'sourceSha256': sourceSha256,
      'nsfw': nsfw,
      'contentTypes': contentTypes,
    };
  }

  factory ProviderDetails.fromMap(Map<String, dynamic> map) {
    final minimum = map['minApiVersion'] ?? 1;
    final notes = map['changelog'];
    return ProviderDetails(
      name: map['name'] as String,
      identifier: map['identifier'] as String,
      version: map['version'] as String,
      minApiVersion: minimum is int ? minimum : 0,
      changelog: notes is String ? notes.trim() : null,
      icon: map['icon'] != null ? map['icon'] as String : null,
      code: map['code'] != null ? map['code'] as String : null,
      supportDownloads: (map['supportDownloads'] ?? false) as bool,
      scriptType: (map['scriptType'] as String?) ?? 'dart',
      allowedHosts: map['allowedHosts'] is List
          ? (map['allowedHosts'] as List).whereType<String>().toList()
          : const <String>[],
      enabled: (map['enabled'] ?? true) as bool,
      repositoryUrl: map['repositoryUrl'] as String?,
      sourceSha256: map['sourceSha256'] as String?,
      nsfw: (map['nsfw'] ?? false) as bool,
      contentTypes: map['contentTypes'] is List
          ? (map['contentTypes'] as List).whereType<String>().toList()
          : const <String>['anime'],
    );
  }

  String toJson() => json.encode(toMap());

  factory ProviderDetails.fromJson(String source) => ProviderDetails.fromMap(json.decode(source) as Map<String, dynamic>);

  /// Throws when [code] no longer matches [sourceSha256].
  ///
  /// The digest is recorded when a catalog entry is installed. Checking it
  /// before evaluation turns a corrupted record, or a provider record swapped
  /// in local storage, into a refused load instead of running different code
  /// under an installed provider's identity. It does not prove the code was
  /// trustworthy in the first place -- that is the catalog signature's job.
  void verifySourceIntegrity(String code) {
    final expected = sourceSha256;
    if (expected == null) return;
    final actual = sha256.convert(utf8.encode(code)).toString();
    if (actual != expected) {
      throw StateError(
        'Provider "$identifier" failed its SHA-256 integrity check.',
      );
    }
  }

  @override
  String toString() {
    return 'ProviderDetails(name: $name, identifier: $identifier, version: $version, minApiVersion: $minApiVersion, changelog: $changelog, icon: $icon, code: $code, supportDownloads: $supportDownloads, scriptType: $scriptType, allowedHosts: $allowedHosts, enabled: $enabled, repositoryUrl: $repositoryUrl, sourceSha256: $sourceSha256, nsfw: $nsfw, contentTypes: $contentTypes)';
  }

  @override
  int get hashCode {
    return name.hashCode ^
      identifier.hashCode ^
      version.hashCode ^
      minApiVersion.hashCode ^
      changelog.hashCode ^
      icon.hashCode ^
      code.hashCode ^
      supportDownloads.hashCode ^
      scriptType.hashCode ^
      Object.hashAll(allowedHosts) ^
      Object.hashAll(contentTypes) ^
      enabled.hashCode ^
      repositoryUrl.hashCode ^
      sourceSha256.hashCode ^
      nsfw.hashCode;
  }

  @override
  bool operator ==(covariant ProviderDetails other) {
    if (identical(this, other)) return true;
  
    return 
      other.name == name &&
      other.identifier == identifier &&
      other.version == version &&
      other.minApiVersion == minApiVersion &&
      other.changelog == changelog &&
      other.icon == icon &&
      other.code == code &&
      other.supportDownloads == supportDownloads &&
      other.scriptType == scriptType &&
      _sameHosts(other.allowedHosts, allowedHosts) &&
      _sameHosts(other.contentTypes, contentTypes) &&
      other.enabled == enabled &&
      other.repositoryUrl == repositoryUrl &&
      other.sourceSha256 == sourceSha256 &&
      other.nsfw == nsfw;
  }

  static bool _sameHosts(List<String> left, List<String> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }
}
