/// Settings come from env.json at build time:
///   flutter run --dart-define-from-file=env.json
/// Only public keys go here. The Gemini key is kept in Supabase secrets.
class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const maptilerKey = String.fromEnvironment('MAPTILER_KEY');

  // If tiles don't load, copy the Raster XYZ URL from the MapTiler dashboard.
  static const mapTileUrl = String.fromEnvironment(
    'MAP_TILE_URL',
    defaultValue: 'https://api.maptiler.com/maps/satellite/256/{z}/{x}/{y}.jpg?key={key}',
  );

  /// Street map (OpenStreetMap's own server: fine for a project, not for heavy use).
  static const streetUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// Satellite photos: MapTiler when a key is set, otherwise Esri World Imagery.
  static String get satelliteUrl => maptilerKey.isEmpty
      ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
      : mapTileUrl.replaceAll('{key}', maptilerKey);

  /// Village, road and place names drawn over the satellite photos.
  static const labelsUrl =
      'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';

  static String get satelliteCredit => maptilerKey.isEmpty
      ? '© Esri, Maxar, Earthstar Geographics'
      : '© MapTiler © OpenStreetMap contributors';

  /// Field pictures use satellite photos, so the farmer recognises the plot.
  static String get tileUrl => satelliteUrl;

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
