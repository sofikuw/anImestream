import 'package:animestream/core/anime/providers/providerDetails.dart';
import 'package:animestream/core/data/providers.dart';

/// Reads and writes installed provider records.
///
/// A provider is only ever installed from a catalog
/// (`ProviderCatalogService`), which validates the manifest, downloads the
/// source over pinned HTTPS and records its SHA-256. There is deliberately no
/// "fetch a provider by identifier" path: the dart_eval era had one that pulled
/// raw `.dart` files from a GitHub repo and executed them in-process, and it
/// was removed for good reason. See `docs/extension-security.md`.
class ProviderManager {
  final _providersPreferences = ProvidersPreferences();

  /// Get an installed provider's complete manifest-backed details.
  Future<ProviderDetails?> getSavedProviderDetails(
    String providerIdentifier,
  ) async {
    return _providersPreferences.getProvider(providerIdentifier);
  }

  /// Get the list of all saved providers.
  Future<List<ProviderDetails>> getSavedProviders() async {
    return await _providersPreferences.listAllProviders();
  }

  /// Save/Install a provider.
  Future<void> saveProvider(ProviderDetails provider) async {
    return await _providersPreferences.saveProvider(provider);
  }

  /// Remove/Uninstall a provider.
  Future<void> removeProvider(ProviderDetails provider) async {
    return await _providersPreferences.removeProvider(provider.identifier);
  }
}
