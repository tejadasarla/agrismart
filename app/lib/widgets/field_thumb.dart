import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../theme.dart';

/// The field as it was drawn: map tiles with the saved outline on top.
/// Not interactive; zoomed to fit the outline.
class FieldMapThumb extends StatelessWidget {
  final List<LatLng> points;
  final double height;
  final double? width;
  final double radius;

  const FieldMapThumb({
    super.key,
    required this.points,
    required this.height,
    this.width,
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: ColoredBox(
          color: const Color(0xFF3D5A3A), // shows until the tiles load, or offline
          child: points.length < 3
              ? const Center(child: Icon(Icons.crop_free, color: AppColors.turmeric))
              : IgnorePointer(
                  child: FlutterMap(
                    // A new key when the shape changes, so the picture zooms to the edited field
                    // (the initial camera fit only runs when the map is first built).
                    key: ValueKey(Object.hashAll(points)),
                    options: MapOptions(
                      initialCameraFit: CameraFit.coordinates(
                        coordinates: points,
                        padding: const EdgeInsets.all(10),
                      ),
                      interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: Config.tileUrl,
                        maxNativeZoom: 18,
                        userAgentPackageName: 'com.agrismart.app',
                      ),
                      PolygonLayer(polygons: [
                        Polygon(
                          points: points,
                          color: AppColors.turmeric.withValues(alpha: 0.3),
                          borderColor: AppColors.turmeric,
                          borderStrokeWidth: 2.5,
                        ),
                      ]),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
