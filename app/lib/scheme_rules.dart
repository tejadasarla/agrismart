import 'i18n.dart';
import 'models.dart';

/// A rough eligibility check from a scheme's rules and the farmer's own data.
/// It is only a hint: the official site or agriculture office decides.
enum Check { yes, no, unknown }

class EligibilityItem {
  final Check state;
  final String text;
  const EligibilityItem(this.state, this.text);
}

/// Statuses in the tracker, in the order a farmer moves through them.
const trackerSteps = ['likely_eligible', 'applied', 'enrolled', 'received'];
const trackedStatuses = {'likely_eligible', 'applied', 'enrolled', 'received', 'rejected'};

String statusLabel(String status) => L.t('st_$status');

String _acres(double a) => a.toStringAsFixed(a == a.roundToDouble() ? 0 : 2);

const _ageOk = {
  '18-40': {'18-40'},
  '18-59': {'18-40', '41-59'},
};

List<EligibilityItem> eligibility(
  Map<String, dynamic> scheme,
  List<FarmField> fields,
  Map<String, dynamic>? profile,
) {
  final rules = (scheme['eligibility_rules'] as Map?)?.cast<String, dynamic>() ?? {};
  final acres = fields.fold<double>(0, (a, f) => a + f.areaAcres);
  final items = <EligibilityItem>[];

  if (rules['state'] != null) {
    final mine = (profile?['state'] as String? ?? '').trim();
    final needed = rules['state'] as String;
    if (mine.isEmpty) {
      items.add(EligibilityItem(Check.unknown, L.t('elAddState')));
    } else {
      final ok = mine.toLowerCase() == needed.toLowerCase();
      items.add(EligibilityItem(ok ? Check.yes : Check.no, L.f(ok ? 'elStateYes' : 'elStateNo', {'state': needed})));
    }
  }
  if (rules['needs_land'] == true) {
    items.add(fields.isEmpty
        ? EligibilityItem(Check.no, L.t('elNoField'))
        : EligibilityItem(Check.yes, L.f('elFields', {'n': fields.length, 'acres': _acres(acres)})));
  }
  if (rules['needs_crop'] == true) {
    final withCrop = fields.where((f) => (f.crop ?? '').isNotEmpty).toList();
    items.add(withCrop.isEmpty
        ? EligibilityItem(Check.no, L.t('elNoCrop'))
        : EligibilityItem(Check.yes, L.f('elCrop', {
            'crop': cap(withCrop.first.crop),
            'field': withCrop.first.name,
            'acres': _acres(withCrop.first.areaAcres),
          })));
  }
  final max = (rules['max_acres'] as num?)?.toDouble();
  if (max != null) {
    if (fields.isEmpty) {
      items.add(EligibilityItem(Check.unknown, L.t('elNoField')));
    } else {
      final ok = acres <= max;
      items.add(EligibilityItem(
        ok ? Check.yes : Check.no,
        L.f(ok ? 'elAcresOk' : 'elAcresOver', {'acres': _acres(acres), 'max': _acres(max)}),
      ));
    }
  }
  final water = (rules['water_sources'] as List?)?.cast<String>();
  if (water != null) {
    final match = fields.where((f) => water.contains(f.waterSource)).toList();
    items.add(match.isEmpty
        ? EligibilityItem(Check.no, L.f('elWaterNo', {'list': water.join(', ')}))
        : EligibilityItem(Check.yes, L.f('elWaterYes', {'source': match.first.waterSource!})));
  }
  final band = rules['age_band'] as String?;
  if (band != null) {
    final mine = profile?['age_band'] as String?;
    if (mine == null) {
      items.add(EligibilityItem(Check.unknown, L.f('elAddAge', {'band': band})));
    } else {
      final ok = (_ageOk[band] ?? {band}).contains(mine);
      items.add(EligibilityItem(ok ? Check.yes : Check.no, L.f(ok ? 'elAgeYes' : 'elAgeNo', {'band': band})));
    }
  }
  return items;
}

/// What the "For you" list shows under a scheme name.
({bool likely, String reason}) eligibilityHint(
  Map<String, dynamic> scheme,
  List<FarmField> fields,
  Map<String, dynamic>? profile,
) {
  if (scheme['status'] == 'verify') return (likely: false, reason: L.t('elVerifying'));
  final items = eligibility(scheme, fields, profile);
  final no = items.where((i) => i.state == Check.no);
  if (no.isNotEmpty) return (likely: false, reason: no.first.text);
  final unknown = items.where((i) => i.state == Check.unknown);
  if (unknown.isNotEmpty) return (likely: false, reason: unknown.first.text);
  final yes = items.where((i) => i.state == Check.yes);
  return (likely: true, reason: yes.isEmpty ? L.t('elOpenToAll') : yes.first.text);
}

/// Papers usually asked for, by scheme category. A reminder only; offices may ask for more.
List<String> documentsFor(String? category) => switch (category) {
      'insurance' => ['docLand', 'docBank', 'docAadhaar', 'docSowing'],
      'credit' => ['docLand', 'docAadhaar', 'docBank', 'docPhoto'],
      'pension' || 'market' => ['docAadhaar', 'docBank'],
      'soil' => ['docAadhaar', 'docSurvey'],
      _ => ['docAadhaar', 'docBank', 'docLand'],
    }
        .map(L.t)
        .toList();
