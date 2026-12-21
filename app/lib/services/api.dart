import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../geo.dart';
import '../i18n.dart';
import '../mandi.dart';
import '../models.dart';
import '../ndvi.dart';

SupabaseClient get sb => Supabase.instance.client;

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class Api {
  // Started by the splash screen while its animation plays. The first screen that asks
  // for the same data takes the result (even if still loading) instead of asking again.
  static final _warm = <String, (DateTime, Future<Object?>)>{};

  static Future<T> _takeWarm<T>(String key, Future<T> Function() load) {
    final warm = _warm.remove(key);
    if (warm == null || DateTime.now().difference(warm.$1) > const Duration(minutes: 2)) return load();
    // If the early request failed, try once more now.
    return warm.$2.then((v) => v as T).catchError((Object _) => load());
  }

  static void _keepWarm(String key, Future<Object?> request) {
    request.ignore(); // an error is handled by whoever takes it
    _warm[key] = (DateTime.now(), request);
  }

  /// Splash screen: start loading what Home shows first (profile, fields, scheme dates,
  /// and the first field's weather and irrigation advice). Completes when all of it is
  /// in, failed or not, so the splash can move on as soon as Home is ready.
  static Future<void> warmUpHome() async {
    if (sb.auth.currentSession == null) return;
    final requests = <Future<Object?>>[_profile(), _schemes(), _schemeEvents()];
    _keepWarm('profile', requests[0]);
    _keepWarm('schemes', requests[1]);
    _keepWarm('schemeEvents', requests[2]);
    final fields = _fields();
    _keepWarm('fields', fields);
    requests.add(fields);
    try {
      final list = await fields;
      if (list.isNotEmpty) {
        final id = list.first.id;
        final weather = _weather(id);
        final advice = _advise(id, 'irrigation');
        _keepWarm('weather:$id', weather);
        _keepWarm('advise:$id:irrigation:${L.lang.value}', advice);
        requests.addAll([weather, advice]);
      }
    } catch (_) {
      // Home shows the error and a retry button.
    }
    await Future.wait(requests.map((r) => r.then<void>((_) {}, onError: (Object _) {})));
  }

  /// Bumped after any field is added, edited or deleted, so open lists reload themselves.
  static final fieldsChanged = ValueNotifier<int>(0);

  /// Bumped when the Home tab is tapped, so Home always shows fresh data.
  static final homeRefresh = ValueNotifier<int>(0);

  /// Bumped after a leaf check is saved, so field histories reload.
  static final scansChanged = ValueNotifier<int>(0);
  // Edge functions
  static Future<Map<String, dynamic>> _fn(String name, Map<String, dynamic> body) async {
    try {
      final res = await sb.functions
          .invoke(name, body: body)
          .timeout(const Duration(seconds: 45));
      final data = res.data;
      if (data is Map<String, dynamic>) {
        if (data['error'] != null) throw ApiException(data['error'].toString());
        return data;
      }
      throw ApiException('Unexpected reply from the server.');
    } on FunctionException catch (e) {
      final d = e.details;
      throw ApiException(d is Map && d['error'] != null ? d['error'].toString() : 'Server error (${e.status}).');
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException('This is taking too long. Please try again.');
    } catch (_) {
      throw ApiException('No internet connection. Please try again.');
    }
  }

  static Future<Map<String, dynamic>> weather(String fieldId, {bool refresh = false}) =>
      refresh ? _weather(fieldId, refresh: true) : _takeWarm('weather:$fieldId', () => _weather(fieldId));

  static Future<Map<String, dynamic>> _weather(String fieldId, {bool refresh = false}) =>
      _fn('weather', {'field_id': fieldId, 'refresh': refresh});

  /// Sentinel-2 greenness of a field (cached on the server for two days).
  static Future<CropHealth> cropHealth(String fieldId, {bool refresh = false}) async =>
      CropHealth.fromJson(await _fn('crop-health', {'field_id': fieldId, 'refresh': refresh}));

  static Future<Map<String, dynamic>> advise(String fieldId, String type, {bool refresh = false}) => refresh
      ? _advise(fieldId, type, refresh: true)
      : _takeWarm('advise:$fieldId:$type:${L.lang.value}', () => _advise(fieldId, type));

  static Future<Map<String, dynamic>> _advise(String fieldId, String type, {bool refresh = false}) =>
      _fn('advise', {'field_id': fieldId, 'type': type, 'language': L.lang.value, 'refresh': refresh});

  static Future<Map<String, dynamic>> diagnose({
    required String crop,
    required List<String> paths,
    Map<String, dynamic>? cnn,
    String? fieldId,
  }) async {
    final res = await _fn('diagnose', {
      'crop': crop,
      'image_paths': paths,
      if (cnn != null) 'cnn': cnn,
      if (fieldId != null) 'field_id': fieldId,
      'language': L.lang.value,
    });
    scansChanged.value++;
    return res;
  }

  static Future<Map<String, dynamic>> ask(
    String question, {
    String? fieldId,
    List<Map<String, String>> history = const [],
  }) =>
      _fn('ask', {
        'question': question,
        if (fieldId != null) 'field_id': fieldId,
        'language': L.lang.value,
        'history': history,
      });

  static Future<List<Map<String, dynamic>>> marketPrices() async =>
      List<Map<String, dynamic>>.from(await sb
          .from('market_prices')
          .select()
          .order('arrival_date', ascending: false)
          .limit(200));

  /// Live mandi prices for the farmer's state. The prices function pulls them
  /// from Agmarknet; if it isn't deployed or fails, show what the table already has.
  static Future<MandiData> mandi({bool refresh = false}) async {
    try {
      final data = await _fn('prices', {'refresh': refresh});
      return MandiData.fromRows(
        List<Map<String, dynamic>>.from(data['rows'] as List? ?? const []),
        district: data['district'] as String?,
        updatedAt: DateTime.tryParse('${data['updated_at']}')?.toLocal(),
      );
    } on ApiException {
      return MandiData.fromRows(await marketPrices());
    }
  }

  // Leaf photos
  static Future<List<String>> uploadLeafPhotos(List<Uint8List> photos) async {
    final uid = sb.auth.currentUser!.id;
    final folder = '$uid/${DateTime.now().millisecondsSinceEpoch}';
    final paths = <String>[];
    for (var i = 0; i < photos.length; i++) {
      final path = '$folder/${i + 1}.jpg';
      await sb.storage.from('leaf-images').uploadBinary(
            path,
            photos[i],
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );
      paths.add(path);
    }
    return paths;
  }

  // ---------- Soil Health Card ----------

  /// Uploads a card photo (.jpg) or PDF (.pdf) to the private soil-cards bucket.
  static Future<String> uploadSoilCard(Uint8List bytes, {required bool pdf}) async {
    final uid = sb.auth.currentUser!.id;
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}.${pdf ? 'pdf' : 'jpg'}';
    await sb.storage.from('soil-cards').uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: pdf ? 'application/pdf' : 'image/jpeg'),
        );
    return path;
  }

  /// Gemini reads the card; returns {test_date, values: {n: {value, sure, rating}, ...}}.
  static Future<Map<String, dynamic>> readSoilCard(String path) =>
      _fn('soil-card', {'path': path, 'language': L.lang.value});

  static Future<SoilTest?> latestSoilTest(String fieldId) async {
    final row = await sb
        .from('soil_tests')
        .select()
        .eq('field_id', fieldId)
        .eq('confirmed_by_farmer', true)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    return row == null ? null : SoilTest.fromMap(row);
  }

  static Future<void> saveSoilTest({
    required String fieldId,
    required Map<String, double> values,
    required Map<String, String> ratings,
    DateTime? testDate,
    String? cardPath,
  }) async {
    await sb.from('soil_tests').insert({
      'field_id': fieldId,
      'test_date': testDate?.toIso8601String().substring(0, 10),
      'source': 'shc',
      ...values,
      'ratings': ratings,
      'card_file_path': cardPath,
      'confirmed_by_farmer': true,
    });
  }

  /// Newest confirmed soil card per field (field id → card).
  static Future<Map<String, SoilTest>> latestSoilTests() async {
    final rows = await sb
        .from('soil_tests')
        .select('id, field_id, test_date, created_at')
        .eq('confirmed_by_farmer', true)
        .order('created_at', ascending: false);
    final byField = <String, SoilTest>{};
    for (final r in rows) {
      byField.putIfAbsent(r['field_id'] as String, () => SoilTest.fromMap(r));
    }
    return byField;
  }

  // ---------- Alerts ----------

  /// Messages the server wrote for this farmer (notifications table).
  static Future<List<Map<String, dynamic>>> notifications() async => List<Map<String, dynamic>>.from(
      await sb.from('notifications').select().order('created_at', ascending: false).limit(30));

  static Future<void> markNotificationsRead(List<String> ids) async {
    if (ids.isEmpty) return;
    await sb.from('notifications').update({'is_read': true}).inFilter('id', ids);
  }

  static Future<String> leafPhotoUrl(String path) =>
      sb.storage.from('leaf-images').createSignedUrl(path, 3600);

  static Future<List<LeafScan>> scans({int limit = 20}) async {
    final rows = await sb
        .from('disease_scans')
        .select()
        .order('created_at', ascending: false)
        .limit(limit);
    return rows.map(LeafScan.fromRow).toList();
  }

  /// Deletes one leaf check and its photos.
  static Future<void> deleteScan(String id) async {
    final rows = await _deleteScans(() => sb.from('disease_scans').delete().eq('id', id).select('image_paths'));
    if (rows.isEmpty) throw ApiException(L.t('deleteFailed'));
  }

  /// Deletes every leaf check linked to a field, and their photos. Returns how many.
  static Future<int> deleteFieldScans(String fieldId) async {
    final rows = await _deleteScans(
      () => sb.from('disease_scans').delete().eq('field_id', fieldId).select('image_paths'),
    );
    if (rows.isEmpty) throw ApiException(L.t('deleteFailed'));
    return rows.length;
  }

  /// Deletes all of the farmer's leaf checks, and their photos. Returns how many.
  static Future<int> deleteAllScans() async {
    final uid = sb.auth.currentUser!.id;
    final rows = await _deleteScans(
      () => sb.from('disease_scans').delete().eq('user_id', uid).select('image_paths'),
    );
    if (rows.isEmpty) throw ApiException(L.t('deleteFailed'));
    return rows.length;
  }

  // The rows go first: if removing a photo fails, the leftover file is still private.
  // RLS only lets a farmer delete their own rows; anything else comes back as no rows.
  static Future<List<Map<String, dynamic>>> _deleteScans(
    Future<List<Map<String, dynamic>>> Function() delete,
  ) async {
    try {
      final rows = await delete();
      await _removeLeafPhotos(rows);
      if (rows.isNotEmpty) scansChanged.value++;
      return rows;
    } catch (e) {
      debugPrint('Delete leaf checks failed: $e');
      throw ApiException(L.t('deleteFailed'));
    }
  }

  static Future<void> _removeLeafPhotos(List<Map<String, dynamic>> rows) async {
    final paths = [
      for (final r in rows) ...((r['image_paths'] as List?)?.cast<String>() ?? const <String>[]),
    ];
    if (paths.isEmpty) return;
    try {
      await sb.storage.from('leaf-images').remove(paths);
    } catch (e) {
      debugPrint('Could not remove leaf photos: $e');
    }
  }

  /// Leaf checks linked to one field, newest first.
  static Future<List<LeafScan>> fieldScans(String fieldId) async {
    final rows = await sb
        .from('disease_scans')
        .select()
        .eq('field_id', fieldId)
        .order('created_at', ascending: false)
        .limit(50);
    return rows.map(LeafScan.fromRow).toList();
  }

  // Fields. The last list is kept in memory so screens can show it instantly
  // and refresh in the background.
  static List<FarmField>? cachedFields;

  static FarmField? cachedField(String id) =>
      cachedFields?.where((f) => f.id == id).firstOrNull;

  static Future<List<FarmField>> fields() => _takeWarm('fields', _fields);

  static Future<List<FarmField>> _fields() async {
    final rows = await sb.from('fields').select().order('created_at');
    return cachedFields = rows.map(FarmField.fromMap).toList();
  }

  static Future<FarmField> field(String id) async {
    final row = await sb.from('fields').select().eq('id', id).maybeSingle();
    if (row == null) throw ApiException('This field has been deleted.');
    return FarmField.fromMap(row);
  }

  static Future<FarmField> createField(List<LatLng> pts, Map<String, dynamic> details) async {
    final g = FieldGeometry.of(pts);
    final row = await sb.from('fields').insert({
      ...details,
      'boundary': FieldGeometry.toGeoJson(pts),
      'area_acres': double.parse(g.acres.toStringAsFixed(3)),
      'perimeter_km': double.parse(g.perimeterKm.toStringAsFixed(3)),
      'centroid_lat': g.centroid.latitude,
      'centroid_lng': g.centroid.longitude,
    }).select().single();
    final field = FarmField.fromMap(row);
    cachedFields = [...?cachedFields, field];
    fieldsChanged.value++;
    return field;
  }

  /// New corners for a saved field: area, perimeter and centre are worked out again.
  static Future<FarmField> updateBoundary(String id, List<LatLng> pts) async {
    final g = FieldGeometry.of(pts);
    final row = await sb.from('fields').update({
      'boundary': FieldGeometry.toGeoJson(pts),
      'area_acres': double.parse(g.acres.toStringAsFixed(3)),
      'perimeter_km': double.parse(g.perimeterKm.toStringAsFixed(3)),
      'centroid_lat': g.centroid.latitude,
      'centroid_lng': g.centroid.longitude,
    }).eq('id', id).select().single();
    final field = FarmField.fromMap(row);
    cachedFields = cachedFields?.map((f) => f.id == id ? field : f).toList();
    fieldsChanged.value++;
    return field;
  }

  static Future<void> updateField(String id, Map<String, dynamic> details) async {
    await sb.from('fields').update(details).eq('id', id);
    fieldsChanged.value++;
  }

  static Future<void> deleteField(String id) async {
    await sb.from('fields').delete().eq('id', id);
    cachedFields = cachedFields?.where((f) => f.id != id).toList();
    fieldsChanged.value++;
  }

  // Profile
  static Future<Map<String, dynamic>?> profile() => _takeWarm('profile', _profile);

  static Future<Map<String, dynamic>?> _profile() async {
    final uid = sb.auth.currentUser?.id;
    if (uid == null) return null;
    return await sb.from('profiles').select().eq('id', uid).maybeSingle();
  }

  /// Gemini translates a batch of screen texts (key → English) into [code].
  static Future<Map<String, String>> translate(String code, Map<String, String> strings) async {
    final res = await _fn('translate', {'language': code, 'strings': strings});
    return ((res['strings'] as Map?) ?? const {}).cast<String, String>();
  }

  static Future<void> saveLanguage(String code) async {
    final uid = sb.auth.currentUser?.id;
    if (uid != null) await sb.from('profiles').update({'language': code}).eq('id', uid);
  }

  // Schemes
  static Future<List<Map<String, dynamic>>> schemes() => _takeWarm('schemes', _schemes);

  static Future<List<Map<String, dynamic>>> _schemes() async =>
      List<Map<String, dynamic>>.from(await sb.from('schemes').select().order('category'));

  // From 45 days back, so windows that opened recently still show.
  static Future<List<Map<String, dynamic>>> schemeEvents() => _takeWarm('schemeEvents', _schemeEvents);

  static Future<List<Map<String, dynamic>>> _schemeEvents() async => List<Map<String, dynamic>>.from(await sb
      .from('scheme_events')
      .select()
      .gte('event_date', DateTime.now().subtract(const Duration(days: 45)).toIso8601String().substring(0, 10))
      .order('event_date'));

  static Future<Map<String, String>> myScheme() async {
    final rows = await sb.from('farmer_schemes').select('scheme_id, status');
    return {for (final r in rows) r['scheme_id'] as String: r['status'] as String};
  }

  static Future<void> setSchemeStatus(String schemeId, String status) => sb.from('farmer_schemes').upsert({
        'user_id': sb.auth.currentUser!.id,
        'scheme_id': schemeId,
        'status': status,
        'updated_at': DateTime.now().toIso8601String(),
      });
}
