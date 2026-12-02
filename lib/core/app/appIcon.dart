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

  static Future<void> set(String icon) async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod('setAppIcon', {'light': icon == light});
    } else if (Platform.isIOS) {
      await _channel.invokeMethod('setAppIcon', {'name': icon == light ? 'AppIconLight' : null});
    } else {
      return;
    }
    await Settings().writeSettings(SettingsModal(appIcon: icon));
  }
}
