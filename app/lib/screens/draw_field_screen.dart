import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../config.dart';
import '../geo.dart';
import '../i18n.dart';
import '../services/api.dart';
import '../services/settings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/field_form.dart';

/// Tap the corners of a field on the satellite map; area and perimeter update live.
/// Corners can be dragged to a new place, and the small dot in the middle of an edge
/// can be dragged out to add a corner there. With [editId] it reshapes a saved field.
class DrawFieldScreen extends StatefulWidget {
  final String? editId;
  const DrawFieldScreen({super.key, this.editId});
  @override
  State<DrawFieldScreen> createState() => _DrawFieldScreenState();
}

class _DrawFieldScreenState extends State<DrawFieldScreen> {
  final _map = MapController();
  final _points = <LatLng>[];
  bool _saving = false;
  static const _start = LatLng(17.9689, 79.5941); // Warangal

  // Dragging a corner: which one, where it started and how far the finger moved.
  int? _dragging;
  LatLng? _dragFrom;
  Offset _dragBy = Offset.zero;
  int? _selected; // tapped corner, can be deleted
  bool _mapReady = false;

  // Live location: blue dot with an accuracy circle, updated as the farmer walks.
  StreamSubscription<Position>? _live;
  LatLng? _me;
  double _meAccuracy = 0;
  bool _centredOnMe = false;
  bool _starting = false; // asking for permission / first fix

  // Place search (OpenStreetMap Nominatim): runs only when the farmer presses search.
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  List<_Place> _results = [];
  bool _searching = false;

  bool get _editing => widget.editId != null;

  @override
  void initState() {
    super.initState();
    if (_editing) _loadField();
    _startLive();
  }

  @override
  void dispose() {
    _live?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // ---------- place search ----------

  Future<void> _findPlace(String text) async {
    final q = text.trim();
    if (q.length < 2) return;
    // Typed coordinates like "17.97, 79.59" go straight there.
    final coords = RegExp(r'^(-?\d+(?:\.\d+)?)\s*[,\s]\s*(-?\d+(?:\.\d+)?)$').firstMatch(q);
    if (coords != null) {
      _searchFocus.unfocus();
      _map.move(LatLng(double.parse(coords[1]!), double.parse(coords[2]!)), 17);
      return;
    }
    setState(() {
      _searching = true;
      _results = [];
    });
    final client = HttpClient()
      ..userAgent = 'AgriSmartAI/1.0 (college project, Android app)'
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': q,
        'format': 'jsonv2',
        'limit': '6',
        'countrycodes': 'in',
        'accept-language': '${L.lang.value},en',
      });
      final res = await (await client.getUrl(uri)).close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw HttpException('status ${res.statusCode}');
      final places = (jsonDecode(body) as List).map((p) => _Place.fromJson((p as Map).cast<String, dynamic>())).toList();
      if (!mounted) return;
      setState(() => _results = places);
      if (places.isEmpty) showSnack(context, L.t('noPlaces'));
    } catch (_) {
      if (mounted) showSnack(context, L.t('searchFailed'));
    } finally {
      client.close();
      if (mounted) setState(() => _searching = false);
    }
  }

  void _goTo(_Place p) {
    _searchFocus.unfocus();
    setState(() => _results = []);
    final b = p.bounds;
    if (b != null) {
      _map.fitCamera(CameraFit.bounds(bounds: b, maxZoom: 17, padding: const EdgeInsets.all(40)));
    } else {
      _map.move(p.point, 16);
    }
  }

  /// Ask for location once and follow it. Without permission the map still works.
  Future<bool> _startLive() async {
    if (_live != null || _starting) return true;
    _starting = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return false;
      // The stream can take a while for its first GPS fix (indoors even longer),
      // so show the last known place at once and ask for a quick fresh fix too.
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) _setMe(last);
      Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 20)),
      ).then(_setMe, onError: (_) {});
      _live = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 2),
      ).listen(_setMe, onError: (_) {});
      return true;
    } catch (_) {
      return false;
    } finally {
      _starting = false;
    }
  }

  Future<void> _loadField() async {
    try {
      final field = Api.cachedField(widget.editId!) ?? await Api.field(widget.editId!);
      if (!mounted) return;
      setState(() => _points
        ..clear()
        ..addAll(field.boundary));
      _fitToField();
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    }
  }

  /// Zoom to the field being edited, once both the map and the corners are ready.
  void _fitToField() {
    if (_mapReady && _points.length >= 3) {
      _map.fitCamera(CameraFit.coordinates(coordinates: _points, padding: const EdgeInsets.all(60)));
    }
  }

  void _setMe(Position pos) {
    if (!mounted) return;
    setState(() {
      _me = LatLng(pos.latitude, pos.longitude);
      _meAccuracy = pos.accuracy;
    });
    _centreOnMeOnce();
  }

  /// New field: start the map where the farmer is standing (once).
  void _centreOnMeOnce() {
    if (_centredOnMe || _editing || _points.isNotEmpty || !_mapReady || _me == null) return;
    _centredOnMe = true;
    _map.move(_me!, 17);
  }

  Future<void> _locate() async {
    // Already following the location: just go there.
    if (_me != null) {
      _map.move(_me!, math.max(_map.camera.zoom, 17));
      return;
    }
    _startLive();
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted) showSnack(context, L.t('locationOff'));
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) showSnack(context, 'Location permission is off. Search or pan the map instead.');
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      _setMe(pos);
      _map.move(LatLng(pos.latitude, pos.longitude), 17);
    } catch (_) {
      if (mounted) showSnack(context, 'Could not get your location.');
    }
  }

  // ---------- tapping and dragging ----------

  /// Index of the corner within [radius] pixels of [p] on screen, if any.
  int? _cornerNear(LatLng p, {double radius = 26}) {
    final cam = _map.camera;
    final at = cam.latLngToScreenPoint(p);
    for (var i = 0; i < _points.length; i++) {
      final c = cam.latLngToScreenPoint(_points[i]);
      if ((c - at).magnitude <= radius) return i;
    }
    return null;
  }

  void _onMapTap(LatLng point) {
    // First tap after a search just closes the results and the keyboard.
    if (_results.isNotEmpty || _searchFocus.hasFocus) {
      _searchFocus.unfocus();
      setState(() => _results = []);
      return;
    }
    // Taps on a corner are handled by the corner itself (select / drag), never as a new corner.
    if (_cornerNear(point) != null) return;
    if (_selected != null) {
      setState(() => _selected = null);
      return;
    }
    setState(() => _points.add(point));
  }

  void _startDrag(int index) {
    setState(() {
      _dragging = index;
      _dragFrom = _points[index];
      _dragBy = Offset.zero;
    });
  }

  void _moveDrag(int index, Offset delta) {
    if (_dragging != index || _dragFrom == null) return;
    _dragBy += delta;
    final cam = _map.camera;
    final from = cam.latLngToScreenPoint(_dragFrom!);
    final to = cam.pointToLatLng(math.Point(from.x + _dragBy.dx, from.y + _dragBy.dy));
    setState(() => _points[index] = to);
  }

  void _endDrag() => setState(() {
        // Finger hardly moved: it was a tap, so select (or unselect) the corner.
        final i = _dragging;
        if (i != null && _dragBy.distance < 8) _selected = _selected == i ? null : i;
        _dragging = null;
        _dragFrom = null;
      });

  /// Dragging the dot in the middle of an edge adds a corner there.
  void _startMidpointDrag(int edge) {
    final a = _points[edge], b = _points[(edge + 1) % _points.length];
    final mid = LatLng((a.latitude + b.latitude) / 2, (a.longitude + b.longitude) / 2);
    setState(() => _points.insert(edge + 1, mid));
    _startDrag(edge + 1);
  }

  void _deleteSelected() {
    final i = _selected;
    if (i == null || i >= _points.length) return;
    setState(() {
      _points.removeAt(i);
      _selected = null;
    });
  }

  // ---------- saving ----------

  Future<void> _save() async {
    if (_points.length < 3) return showSnack(context, 'Tap at least 3 corners.');
    if (FieldGeometry.selfIntersects(_points)) {
      return showSnack(context, 'The edges cross. Drag the corners so the lines do not cross.');
    }
    final g = FieldGeometry.of(_points);
    if (g.acres < 0.02 || g.acres > 500) return showSnack(context, 'That area looks wrong (${g.acres.toStringAsFixed(2)} acres).');

    if (_editing) {
      setState(() => _saving = true);
      try {
        await Api.updateBoundary(widget.editId!, _points);
        if (!mounted) return;
        showSnack(context, L.t('boundarySaved'));
        context.canPop() ? context.pop(true) : context.go('/fields/${widget.editId}');
      } catch (e) {
        if (mounted) showSnack(context, 'Could not save: $e');
      } finally {
        if (mounted) setState(() => _saving = false);
      }
      return;
    }

    final details = await showFieldForm(context);
    if (details == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final field = await Api.createField(_points, details);
      if (mounted) context.go('/fields/${field.id}');
    } catch (e) {
      if (mounted) showSnack(context, 'Could not save: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ---------- layout ----------

  @override
  Widget build(BuildContext context) {
    final g = FieldGeometry.of(_points);
    // Map on top, measurement panel underneath. The Stack needs a fixed size
    // (from Expanded), otherwise it shrinks to the height of the top bar.
    return Scaffold(
      body: Column(children: [
        Expanded(
          child: Stack(children: [
            Positioned.fill(child: _mapView()),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _topBar(),
                if (_results.isNotEmpty) _resultsList(),
              ]),
            ),
            Positioned(left: 16, right: 130, bottom: 34, child: _hint()),
            Positioned(right: 16, bottom: 34, child: _layerToggle()),
          ]),
        ),
        _panel(g),
      ]),
    );
  }

  Widget _mapView() => FlutterMap(
        mapController: _map,
        options: MapOptions(
          initialCenter: _start,
          initialZoom: 15,
          maxZoom: 20,
          // No rotating while drawing, and the map holds still while a corner is dragged.
          interactionOptions: InteractionOptions(
            flags: _dragging != null ? InteractiveFlag.none : InteractiveFlag.all & ~InteractiveFlag.rotate,
          ),
          onTap: (_, point) => _onMapTap(point),
          onMapReady: () {
            _mapReady = true;
            _fitToField();
            _centreOnMeOnce();
          },
          // A long press drops a corner exactly where the farmer is standing.
          onLongPress: (_, __) {
            if (_me != null) setState(() => _points.add(_me!));
          },
        ),
        children: [
          if (Settings.satellite.value) ...[
            // Rural imagery often stops at zoom 18; closer than that the photo is enlarged.
            TileLayer(urlTemplate: Config.satelliteUrl, maxNativeZoom: 18, userAgentPackageName: 'com.agrismart.app'),
            TileLayer(urlTemplate: Config.labelsUrl, maxNativeZoom: 18, userAgentPackageName: 'com.agrismart.app'),
          ] else
            TileLayer(urlTemplate: Config.streetUrl, maxNativeZoom: 19, userAgentPackageName: 'com.agrismart.app'),
          // Where the farmer is now (under the field, so corners stay easy to grab).
          if (_me != null) ...[
            CircleLayer(circles: [
              CircleMarker(
                point: _me!,
                radius: _meAccuracy.clamp(3, 200).toDouble(),
                useRadiusInMeter: true,
                color: AppColors.rain.withValues(alpha: 0.15),
                borderColor: AppColors.rain.withValues(alpha: 0.5),
                borderStrokeWidth: 1,
              ),
            ]),
            MarkerLayer(markers: [
              Marker(
                point: _me!,
                width: 22,
                height: 22,
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.rain,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 4)],
                    ),
                  ),
                ),
              ),
            ]),
          ],
          if (_points.length >= 3)
            PolygonLayer(polygons: [
              Polygon(
                points: List.of(_points),
                color: AppColors.turmeric.withValues(alpha: 0.25),
                borderColor: AppColors.turmeric,
                borderStrokeWidth: 3,
              ),
            ])
          else if (_points.length == 2)
            PolylineLayer(polylines: [
              Polyline(points: List.of(_points), color: AppColors.turmeric, strokeWidth: 3),
            ]),
          MarkerLayer(
            markers: [
              // Small "add a corner" dots in the middle of each edge. They stay in the
              // tree while dragging (only hidden), because the drag that started on one
              // keeps sending its finger events to it.
              if (_points.length >= 3)
                for (var i = 0; i < _points.length; i++)
                  Marker(
                    point: _middle(i),
                    width: 36,
                    height: 36,
                    child: _Handle(
                      onDown: () => _startMidpointDrag(i),
                      onMove: (d) => _moveDrag(_dragging ?? -1, d),
                      onUp: _endDrag,
                      child: Opacity(
                        opacity: _dragging == null ? 1 : 0,
                        child: const _Dot(size: 12, fill: Color(0xCCFFFFFF), ring: AppColors.turmeric, ringWidth: 2),
                      ),
                    ),
                  ),
              for (var i = 0; i < _points.length; i++)
                Marker(
                  point: _points[i],
                  width: 44,
                  height: 44,
                  child: _Handle(
                    onDown: () => _startDrag(i),
                    onMove: (d) => _moveDrag(i, d),
                    onUp: _endDrag,
                    child: _Dot(
                      size: _dragging == i ? 28 : 22,
                      fill: _selected == i ? AppColors.turmeric : Colors.white,
                      ring: _selected == i ? AppColors.ink : AppColors.turmeric,
                      ringWidth: 3,
                    ),
                  ),
                ),
            ],
          ),
          // Small credit line in the corner (the map's own strip is too big for a phone).
          Align(
            alignment: Alignment.bottomRight,
            child: Container(
              margin: const EdgeInsets.all(4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                Settings.satellite.value ? Config.satelliteCredit : '© OpenStreetMap contributors',
                style: const TextStyle(fontSize: 10, color: AppColors.ink),
              ),
            ),
          ),
        ],
      );

  Widget _oneLine(String text) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, maxLines: 1, softWrap: false),
      );

  /// Switch between satellite photos and the street map (remembered on the phone).
  Widget _layerToggle() {
    final sat = Settings.satellite.value;
    return Material(
      color: Colors.white,
      elevation: 2,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await Settings.setSatellite(!sat);
          if (mounted) setState(() {});
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(sat ? Icons.map_outlined : Icons.satellite_alt_outlined, size: 20, color: AppColors.ink),
            const SizedBox(width: 6),
            // Shows what a tap switches to.
            Text(
              sat ? L.t('streetMap') : L.t('satellite'),
              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
          ]),
        ),
      ),
    );
  }

  LatLng _middle(int i) {
    final a = _points[i], b = _points[(i + 1) % _points.length];
    return LatLng((a.latitude + b.latitude) / 2, (a.longitude + b.longitude) / 2);
  }

  Widget _topBar() => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            _MapButton(
              icon: Icons.arrow_back,
              label: 'Back',
              onTap: () => context.canPop() ? context.pop() : context.go('/fields'),
            ),
            const SizedBox(width: 10),
            Expanded(child: _searchField()),
            const SizedBox(width: 10),
            _MapButton(icon: Icons.my_location, label: 'My location', onTap: _locate),
          ]),
        ),
      );

  Widget _searchField() => Material(
        color: Colors.white,
        elevation: 2,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 48,
          child: TextField(
            controller: _search,
            focusNode: _searchFocus,
            textInputAction: TextInputAction.search,
            onSubmitted: _findPlace,
            onChanged: (_) => setState(() {}), // show or hide the clear button
            maxLines: 1,
            textAlignVertical: TextAlignVertical.center, // centred in the 48 px box
            style: const TextStyle(fontSize: 15, color: AppColors.ink),
            decoration: InputDecoration(
              hintText: L.t('searchPlaces'),
              hintMaxLines: 1,
              hintStyle: const TextStyle(fontSize: 15, color: AppColors.muted, overflow: TextOverflow.ellipsis),
              filled: false,
              isDense: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              prefixIcon: const Icon(Icons.search, color: AppColors.muted),
              prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 48),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() {
                            _search.clear();
                            _results = [];
                          }),
                        ),
            ),
          ),
        ),
      );

  Widget _resultsList() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Material(
          color: Colors.white,
          elevation: 4,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final p in _results)
              ListTile(
                leading: const Icon(Icons.place_outlined),
                title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(p.detail, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => _goTo(p),
              ),
          ]),
        ),
      );

  Widget _hint() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: AppColors.ink.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(16)),
        child: Text(
          _points.length >= 3
              ? L.t('dragHint')
              : _me != null && _points.isEmpty
                  ? L.t('youAreHere')
                  : L.t('tapCorners'),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5),
        ),
      );

  Widget _panel(FieldGeometry g) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        decoration: const BoxDecoration(color: AppColors.ground),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                child: StatTile(L.t('area'), '${g.acres.toStringAsFixed(2)} acres', dark: true),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatTile(L.t('perimeter'), '${g.perimeterKm.toStringAsFixed(2)} km'),
              ),
            ]),
            const SizedBox(height: 12),
            // Labels stay on one line: they shrink a little instead of wrapping.
            Row(children: [
              Expanded(
                flex: 4,
                child: _selected != null
                    ? OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.bad,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: _deleteSelected,
                        icon: const Icon(Icons.delete_outline),
                        label: _oneLine(L.t('deleteCorner')),
                      )
                    : OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
                        onPressed: _points.isEmpty ? null : () => setState(() => _points.removeLast()),
                        icon: const Icon(Icons.undo),
                        label: _oneLine(L.t('undo')),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 5,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.check),
                  label: _oneLine(_editing ? L.t('saveBoundary') : L.t('saveField')),
                ),
              ),
            ]),
          ]),
        ),
      );
}

/// Raw pointer handling for a corner. A Listener takes no part in the gesture arena,
/// so it sees the finger even while the map's own gestures are listening; the map
/// itself is frozen during the drag (InteractiveFlag.none).
class _Handle extends StatelessWidget {
  final VoidCallback onDown;
  final ValueChanged<Offset> onMove;
  final VoidCallback onUp;
  final Widget child;
  const _Handle({required this.onDown, required this.onMove, required this.onUp, required this.child});

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => onDown(),
        onPointerMove: (e) => onMove(e.delta),
        onPointerUp: (_) => onUp(),
        onPointerCancel: (_) => onUp(),
        child: Center(child: child),
      );
}

class _Dot extends StatelessWidget {
  final double size;
  final Color fill;
  final Color ring;
  final double ringWidth;
  const _Dot({required this.size, required this.fill, required this.ring, required this.ringWidth});

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(color: ring, width: ringWidth),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))],
        ),
      );
}

class _MapButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _MapButton({required this.icon, required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: IconButton(onPressed: onTap, icon: Icon(icon), tooltip: label, iconSize: 24),
      );
}

/// One search result from OpenStreetMap Nominatim.
class _Place {
  final String name; // "Hanamkonda"
  final String detail; // "Warangal, Telangana, India"
  final LatLng point;
  final LatLngBounds? bounds;
  const _Place(this.name, this.detail, this.point, this.bounds);

  factory _Place.fromJson(Map<String, dynamic> j) {
    final parts = '${j['display_name'] ?? ''}'.split(',').map((s) => s.trim()).toList();
    final box = (j['boundingbox'] as List?)?.map((v) => double.tryParse('$v')).toList();
    final bounds = box != null && box.length == 4 && !box.contains(null)
        ? LatLngBounds(LatLng(box[0]!, box[2]!), LatLng(box[1]!, box[3]!)) // [south, north, west, east]
        : null;
    return _Place(
      parts.first,
      parts.skip(1).join(', '),
      LatLng(double.parse('${j['lat']}'), double.parse('${j['lon']}')),
      bounds,
    );
  }
}
