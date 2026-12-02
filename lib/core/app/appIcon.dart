import 'dart:io';

import 'package:animestream/core/app/runtimeDatas.dart';
import 'package:animestream/core/data/settings.dart';
import 'package:animestream/core/data/types.dart';
import 'package:flutter/services.dart';

/// The launcher icon the user picked.
///
/// Android swaps between two `activity-alias` launcher entries (the enabled
/// one decides what the home screen shows); iOS swaps between the `AppIcon` and
/// `AppIconLight` asset sets with `setAlternateIconName`. Both are handled by
/// the `animestream.app/utils` channel.
class AppIcon {
  static const String mint = 'mint';
  static const String light = 'light';

  static const MethodChannel _channel = MethodChannel('animestream.app/utils');

  static String get current => currentUserSettings?.appIcon ?? mint;

  static Future<bool> set(String icon) async {
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod('setAppIcon', {'light': icon == light});
      } else if (Platform.isIOS) {
        final ok = await _channel.invokeMethod<bool>('setAppIcon', {'name': icon == light ? 'AppIconLight' : null});
        if (ok == false) return false;
      } else {
        return false;
      }
      await Settings().writeSettings(SettingsModal(appIcon: icon));
      return true;
    } catch (_) {
      return false;
    }
  }
}
