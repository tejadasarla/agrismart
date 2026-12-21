import 'package:latlong2/latlong.dart';

import 'geo.dart';

class FarmField {
  final String id;
  final String name;
  final double areaAcres;
  final double? perimeterKm;
  final double lat;
  final double lng;
  final String? soilType;
  final String? crop;
  final String? season;
  final String? waterSource;
  final List<LatLng> boundary;

  FarmField({
    required this.id,
    required this.name,
    required this.areaAcres,
    required this.perimeterKm,
    required this.lat,
    required this.lng,
    required this.soilType,
    required this.crop,
    required this.season,
    required this.waterSource,
    required this.boundary,
  });

  factory FarmField.fromMap(Map<String, dynamic> m) => FarmField(
        id: m['id'] as String,
        name: m['name'] as String,
        areaAcres: (m['area_acres'] as num).toDouble(),
        perimeterKm: (m['perimeter_km'] as num?)?.toDouble(),
        lat: (m['centroid_lat'] as num).toDouble(),
        lng: (m['centroid_lng'] as num).toDouble(),
        soilType: m['soil_type'] as String?,
        crop: m['crop'] as String?,
        // Always today's season (Kharif / Rabi / Zaid), whatever was saved earlier.
        season: seasonFor(DateTime.now()),
        waterSource: m['water_source'] as String?,
        boundary: FieldGeometry.fromGeoJson(m['boundary']),
      );

  String get summary => [
        '${areaAcres.toStringAsFixed(2)} acres',
        if (crop != null && crop!.isNotEmpty) _cap(crop!),
      ].join(' · ');
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String cap(String? s) => s == null ? '—' : _cap(s);

/// Choices shown in the field form (values match the database check constraints).
const cropChoices = ['rice', 'maize', 'cotton', 'groundnut', 'chickpea', 'pigeonpeas', 'mungbean', 'blackgram', 'other'];
const seasonChoices = ['kharif', 'rabi', 'zaid'];

/// Indian crop season for a date: Kharif (monsoon, June-September),
/// Rabi (winter, October-February), Zaid (summer, March-May).
String seasonFor(DateTime date) => switch (date.month) {
      >= 6 && <= 9 => 'kharif',
      >= 3 && <= 5 => 'zaid',
      _ => 'rabi',
    };
const soilChoices = ['black', 'red', 'sandy', 'alluvial', 'loamy', 'clay', 'other'];
const waterChoices = ['borewell', 'canal', 'well', 'tank', 'rainfed', 'other'];

// Crops offered on the leaf check screen. Maize, tomato, potato, rice,
// groundnut and chilli are covered by the phone model; the rest go to Gemini only.
const scanCropChoices = [
  'rice',
  'cotton',
  'maize',
  'groundnut',
  'tomato',
  'chilli',
  'potato',
  'other',
];

/// One leaf check, either straight from the `diagnose` function or loaded
/// from the `disease_scans` table.
class LeafScan {
  final String? id;
  final String crop;
  final String label;
  final double? confidence;
  final String status; // ok | low_confidence | needs_expert | reviewed
  final String? basis;
  final String? severity;
  final String? explanation;
  final List<String> steps;
  final String? alternative;
  final bool retakePhotos;
  final String? expertNote;
  final List<String> imagePaths;
  final DateTime? createdAt;
  final bool phoneOnly;
  final String? fieldId;

  LeafScan({
    this.id,
    required this.crop,
    required this.label,
    required this.confidence,
    required this.status,
    this.basis,
    this.severity,
    this.explanation,
    this.steps = const [],
    this.alternative,
    this.retakePhotos = false,
    this.expertNote,
    this.imagePaths = const [],
    this.createdAt,
    this.phoneOnly = false,
    this.fieldId,
  });

  factory LeafScan.fromResponse(
    Map<String, dynamic> m,
    String crop,
    List<String> paths,
  ) =>
      LeafScan(
        id: m['scan_id'] as String?,
        crop: crop,
        label: m['label'] as String? ?? 'Unclear',
        confidence: (m['confidence'] as num?)?.toDouble(),
        status: m['status'] as String? ?? 'needs_expert',
        basis: m['basis'] as String?,
        severity: m['severity'] as String?,
        explanation: m['explanation'] as String?,
        steps: (m['steps'] as List?)?.cast<String>() ?? const [],
        alternative: m['alternative'] as String?,
        retakePhotos: m['retake_photos'] == true,
        imagePaths: paths,
        createdAt: DateTime.tryParse('${m['created_at']}')?.toLocal(),
      );

  factory LeafScan.fromRow(Map<String, dynamic> m) {
    final ai = (m['llm_result'] as Map?)?.cast<String, dynamic>() ?? {};
    final usedPhoneModel = m['cnn_result'] != null;
    final usedGemini = m['llm_result'] != null;
    return LeafScan(
      id: m['id'] as String?,
      crop: m['crop'] as String? ?? '',
      label: m['final_label'] as String? ?? 'Unclear',
      confidence: (m['confidence'] as num?)?.toDouble(),
      status: m['status'] as String? ?? 'needs_expert',
      basis: !usedGemini
          ? 'phone_model_only'
          : (!usedPhoneModel ? 'gemini_only_no_confidence_score' : null),
      alternative: usedPhoneModel && ai['agrees_with_cnn'] == false
          ? ai['likely_disease'] as String?
          : null,
      retakePhotos: ai['image_quality'] == 'poor',
      severity: ai['severity'] as String?,
      explanation: ai['explanation'] as String?,
      steps: (ai['steps'] as List?)?.cast<String>() ?? const [],
      expertNote: m['expert_note'] as String?,
      imagePaths: (m['image_paths'] as List?)?.cast<String>() ?? const [],
      createdAt: DateTime.tryParse('${m['created_at']}')?.toLocal(),
      fieldId: m['field_id'] as String?,
    );
  }

  /// "Tomato: Early blight" -> "Early blight"
  String get diseaseName {
    final name = label.contains(':') ? label.split(':').last.trim() : label;
    return name.toLowerCase() == 'healthy' ? 'Healthy' : name;
  }

  bool get isHealthy => diseaseName == 'Healthy';

  /// Gemini could not tell (blurry photos, not a leaf).
  bool get isUnclear => diseaseName.toLowerCase() == 'unclear';
}

/// How a field's leaves changed between its two newest clear checks.
enum ScanTrend { first, healthy, better, worse, same, changed, newProblem }

const _severityRank = {'none': 0, 'mild': 1, 'moderate': 2, 'severe': 3};

/// [scans] must be newest first. Unclear checks are skipped.
ScanTrend scanTrend(List<LeafScan> scans) {
  final clear = scans.where((s) => !s.isUnclear).toList();
  if (clear.length < 2) return ScanTrend.first;
  final now = clear[0];
  final before = clear[1];
  if (now.isHealthy) return before.isHealthy ? ScanTrend.healthy : ScanTrend.better;
  if (before.isHealthy) return ScanTrend.newProblem;
  if (now.diseaseName.toLowerCase() != before.diseaseName.toLowerCase()) {
    return ScanTrend.changed;
  }
  // Same disease: only Gemini rates severity, so a check without it says nothing.
  final a = _severityRank[now.severity];
  final b = _severityRank[before.severity];
  if (a == null || b == null || a == b) return ScanTrend.same;
  return a < b ? ScanTrend.better : ScanTrend.worse;
}

// ---------- Soil Health Card ----------

/// Tone of a rating pill: bad = red, warn = amber, good = green, plain = grey.
enum Tone { bad, warn, good, plain }

class SoilRating {
  final String code; // saved in soil_tests.ratings, e.g. "low"
  final Tone tone;
  const SoilRating(this.code, this.tone);
}

/// One value printed on a Soil Health Card, with the usual Indian rating limits.
class SoilParam {
  final String key; // column in soil_tests
  final String en;
  final String hi;
  final String unit;
  final String short; // for the pills on Field details, e.g. "N"
  final SoilRating Function(double v) rate;
  const SoilParam(this.key, this.en, this.hi, this.unit, this.short, this.rate);
}

SoilRating _lmh(double v, double low, double high) => v < low
    ? const SoilRating('low', Tone.bad)
    : v <= high
        ? const SoilRating('medium', Tone.warn)
        : const SoilRating('high', Tone.good);

// Micronutrients: below the critical limit is "low", otherwise "ok".
SoilRating _critical(double v, double limit) =>
    v < limit ? const SoilRating('low', Tone.bad) : const SoilRating('ok', Tone.good);

SoilRating _ph(double v) {
  if (v < 5.5) return const SoilRating('strongly_acidic', Tone.warn);
  if (v < 6.5) return const SoilRating('acidic', Tone.plain);
  if (v <= 7.5) return const SoilRating('neutral', Tone.good);
  if (v <= 8.5) return const SoilRating('alkaline', Tone.plain);
  return const SoilRating('strongly_alkaline', Tone.warn);
}

SoilRating _ec(double v) => v < 1
    ? const SoilRating('normal', Tone.good)
    : v <= 2
        ? const SoilRating('medium', Tone.warn)
        : const SoilRating('high', Tone.bad);

/// Same order as the card. Limits: N 280/560, P 10/25, K 120/280 kg/ha; OC 0.5/0.75 %;
/// critical limits S 10, Zn 0.6, Fe 4.5, Cu 0.2, Mn 2, B 0.5 ppm.
final soilParams = <SoilParam>[
  SoilParam('n', 'Nitrogen (N)', 'नाइट्रोजन (N)', 'kg/ha', 'N', (v) => _lmh(v, 280, 560)),
  SoilParam('p', 'Phosphorus (P)', 'फॉस्फोरस (P)', 'kg/ha', 'P', (v) => _lmh(v, 10, 25)),
  SoilParam('k', 'Potassium (K)', 'पोटाश (K)', 'kg/ha', 'K', (v) => _lmh(v, 120, 280)),
  SoilParam('ph', 'pH', 'pH', '', 'pH', _ph),
  SoilParam('ec', 'EC', 'EC', 'dS/m', 'EC', _ec),
  SoilParam('oc', 'Organic C', 'जैविक कार्बन', '%', 'OC', (v) => _lmh(v, 0.5, 0.75)),
  SoilParam('s', 'Sulphur (S)', 'सल्फर (S)', 'ppm', 'Sulphur', (v) => _critical(v, 10)),
  SoilParam('zn', 'Zinc (Zn)', 'ज़िंक (Zn)', 'ppm', 'Zinc', (v) => _critical(v, 0.6)),
  SoilParam('fe', 'Iron (Fe)', 'आयरन (Fe)', 'ppm', 'Iron', (v) => _critical(v, 4.5)),
  SoilParam('cu', 'Copper (Cu)', 'कॉपर (Cu)', 'ppm', 'Copper', (v) => _critical(v, 0.2)),
  SoilParam('mn', 'Manganese', 'मैंगनीज़', 'ppm', 'Manganese', (v) => _critical(v, 2)),
  SoilParam('b', 'Boron (B)', 'बोरॉन (B)', 'ppm', 'Boron', (v) => _critical(v, 0.5)),
];

/// "182", "0.41", "7.9" — no trailing zeros.
String soilNumber(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// A saved row from soil_tests.
class SoilTest {
  final String id;
  final DateTime? testDate;
  final DateTime createdAt;
  final Map<String, double> values;
  const SoilTest({required this.id, required this.testDate, required this.createdAt, required this.values});

  factory SoilTest.fromMap(Map<String, dynamic> m) => SoilTest(
        id: m['id'] as String,
        testDate: m['test_date'] == null ? null : DateTime.tryParse(m['test_date'] as String),
        createdAt: DateTime.parse(m['created_at'] as String),
        values: {
          for (final p in soilParams)
            if (m[p.key] != null) p.key: (m[p.key] as num).toDouble(),
        },
      );
}
