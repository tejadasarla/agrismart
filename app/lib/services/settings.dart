import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small app settings kept on the phone (set on the Me screen).
class Settings {
  static late SharedPreferences _prefs;

  /// Read new answers out loud on Ask AgriSmart without tapping Listen.
  static final readAloud = ValueNotifier<bool>(false);

  /// Satellite photos (true) or street map (false) on the field map.
  static final satellite = ValueNotifier<bool>(true);

  /// Alert types the farmer switched off: weather, crop, scheme, price.
  static final mutedAlerts = ValueNotifier<Set<String>>({});

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    readAloud.value = _prefs.getBool('read_aloud') ?? false;
    satellite.value = _prefs.getBool('map_satellite') ?? true;
    mutedAlerts.value = (_prefs.getStringList('alerts_muted') ?? const []).toSet();
  }

  static Future<void> setReadAloud(bool on) async {
    readAloud.value = on;
    await _prefs.setBool('read_aloud', on);
  }

  static Future<void> setSatellite(bool on) async {
    satellite.value = on;
    await _prefs.setBool('map_satellite', on);
  }

  static Future<void> setAlertType(String type, bool on) async {
    final muted = {...mutedAlerts.value};
    on ? muted.remove(type) : muted.add(type);
    mutedAlerts.value = muted;
    await _prefs.setStringList('alerts_muted', muted.toList());
  }
}
