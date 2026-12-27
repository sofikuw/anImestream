import 'package:animestream/core/anime/providers/animeProvider.dart';
import 'package:animestream/core/anime/providers/eiraProviderPlugin.dart';
import 'package:animestream/core/anime/providers/javascriptAnimeProvider.dart';
import 'package:animestream/core/anime/providers/providerDetails.dart';
import 'package:animestream/core/anime/providers/providerManager.dart';
import 'package:animestream/core/extensions/javascript/javascript_provider_http.dart';
import 'package:animestream/core/extensions/javascript/javascript_runtime.dart';
import 'package:http/http.dart' as http;

/// Creates and caches adapters for installed JavaScript and Provins (Eira)
/// anime providers.
class ProviderPlugin {
  ProviderPlugin({
    ProviderManager? providerManager,
    http.Client Function()? clientFactory,
  })  : _providerManager = providerManager ?? ProviderManager(),
        _clientFactory = clientFactory;

  final ProviderManager _providerManager;
  final http.Client Function()? _clientFactory;
  final Map<String, JavaScriptAnimeProvider> _compiledProviders =
      <String, JavaScriptAnimeProvider>{};
  final Map<String, Future<EiraProviderPlugin>> _eiraProviders =
      <String, Future<EiraProviderPlugin>>{};

  Future<AnimeProvider?> getProvider(
    String provider, {
    String? testCode,
  }) async {
    if (provider.trim().isEmpty && testCode == null) return null;

    if (testCode == null) {
      final cachedJs = _compiledProviders[provider];
      if (cachedJs != null) {
        if (cachedJs.isUsable) return cachedJs;
        _compiledProviders.remove(provider);
        await cachedJs.dispose();
      }
      final cachedEira = _eiraProviders[provider];
      if (cachedEira != null) {
        final loaded = await cachedEira;
        if (!loaded.isDisposed) return loaded;
        _eiraProviders.remove(provider);
      }
    }

    final details = testCode == null
        ? await _providerManager.getSavedProviderDetails(provider)
        : ProviderDetails(
            name: provider,
            identifier: provider,
            version: 'test',
            code: testCode,
            scriptType: 'javascript',
          );
    if (details == null ||
        !details.enabled ||
        details.code == null ||
        details.code!.trim().isEmpty) {
      return null;
    }

    if (details.isProvins) {
      final issue = details.compatibilityIssue;
      if (issue != null) throw FormatException(issue);
      final code = details.code!;
      details.verifySourceIntegrity(code);
      if (testCode != null) return EiraProviderPlugin.load(code);
      final pending = _eiraProviders.putIfAbsent(
        provider,
        () => EiraProviderPlugin.load(code),
      );
      try {
        return await pending;
      } catch (_) {
        if (identical(_eiraProviders[provider], pending)) {
          _eiraProviders.remove(provider);
        }
        rethrow;
      }
    }

    if (!details.isJavaScript) {
      return null;
    }

    final httpBridge = JavaScriptProviderHttp(
      allowedHosts: details.allowedHosts,
      clientFactory: _clientFactory,
    );
    final runtime = JavaScriptRuntime(
      httpRequestHandler: httpBridge.request,
    );
    final adapter = JavaScriptAnimeProvider(
      details: details,
      runtime: runtime,
    );
    if (testCode == null) _compiledProviders[provider] = adapter;
    return adapter;
  }

  /// Release one cached provider runtime.
  Future<void> disposeProvider(String identifier) async {
    final jsProvider = _compiledProviders.remove(identifier);
    await jsProvider?.dispose();
    final eiraPending = _eiraProviders.remove(identifier);
    if (eiraPending != null) {
      try {
        (await eiraPending).dispose();
      } catch (_) {
        // Ignore load failures while unloading.
      }
    }
  }

  /// Release all cached provider runtimes.
  Future<void> disposeAll() async {
    final jsProviders = _compiledProviders.values.toList(growable: false);
    _compiledProviders.clear();
    final eiraProviders = _eiraProviders.values.toList(growable: false);
    _eiraProviders.clear();
    await Future.wait(<Future<void>>[
      ...jsProviders.map((provider) => provider.dispose()),
      ...eiraProviders.map((pending) async {
        try {
          (await pending).dispose();
        } catch (_) {
          // Ignore load failures while unloading.
        }
      }),
    ]);
  }
}
