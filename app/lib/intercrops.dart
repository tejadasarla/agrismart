/// Crop mixes that share one field at the same time (intercropping), with the row
/// ratios recommended by Indian agricultural universities and ICAR research.
/// The "why" text for each one is the i18n key `ic_` followed by its id.
///
/// Sources:
///  - PJTSAU kharif advice: cotton + red gram 6:1 on rainfed light soils.
///  - PJTSAU AICRP on Integrated Farming Systems: pigeon pea + maize 1:3,
///    pigeon pea + green gram 1:7.
///  - TNAU Agritech: cotton + black gram 1:1, maize + green gram 1:2,
///    groundnut + red gram 6:1 (4:1 with short-duration red gram),
///    groundnut + black gram 4:1, groundnut + sunflower 6:2,
///    red gram + black gram 1:3, groundnut + red gram + castor, red gram on bunds.
///  - ICAR research: chickpea + mustard 4:1.
class Intercrop {
  final String id;
  final List<String> crops; // first one is the main crop
  final int? mainRows; // row ratio main : partner; null when not grown in rows
  final int? partnerRows;
  final String water; // rainfed | irrigated | both
  final String source;
  final String layout; // rows | separate | bund
  const Intercrop(this.id, this.crops, this.mainRows, this.partnerRows, this.water, this.source, this.layout);

  int get cropCount => crops.length;
}

const intercrops = <Intercrop>[
  Intercrop('cotton_redgram', ['cotton', 'redgram'], 6, 1, 'rainfed', 'PJTSAU, Telangana', 'rows'),
  Intercrop('cotton_blackgram', ['cotton', 'blackgram'], 1, 1, 'both', 'TNAU', 'rows'),
  Intercrop('maize_redgram', ['maize', 'redgram'], 3, 1, 'both', 'PJTSAU research', 'rows'),
  Intercrop('maize_greengram', ['maize', 'greengram'], 1, 2, 'both', 'TNAU', 'rows'),
  Intercrop('groundnut_redgram', ['groundnut', 'redgram'], 6, 1, 'rainfed', 'TNAU', 'rows'),
  Intercrop('groundnut_blackgram', ['groundnut', 'blackgram'], 4, 1, 'both', 'TNAU', 'rows'),
  Intercrop('groundnut_sunflower', ['groundnut', 'sunflower'], 6, 2, 'both', 'TNAU', 'rows'),
  Intercrop('groundnut_redgram_castor', ['groundnut', 'redgram', 'castor'], null, null, 'rainfed', 'TNAU', 'separate'),
  Intercrop('redgram_blackgram', ['redgram', 'blackgram'], 1, 3, 'both', 'TNAU', 'rows'),
  Intercrop('redgram_greengram', ['redgram', 'greengram'], 1, 7, 'both', 'PJTSAU research', 'rows'),
  Intercrop('chickpea_mustard', ['chickpea', 'mustard'], 4, 1, 'both', 'ICAR research', 'rows'),
  Intercrop('rice_bund_redgram', ['rice', 'redgram'], null, null, 'irrigated', 'TNAU', 'bund'),
];

/// The field form uses dataset crop names; the mixes use everyday ones.
String intercropKey(String? crop) => switch (crop) {
      'pigeonpeas' => 'redgram',
      'mungbean' => 'greengram',
      _ => crop ?? '',
    };

/// Mixes that include [crop]: the ones where it is the main crop first.
List<Intercrop> intercropsFor(String? crop) {
  final key = intercropKey(crop);
  final main = intercrops.where((i) => i.crops.first == key);
  final partner = intercrops.where((i) => i.crops.first != key && i.crops.contains(key));
  return [...main, ...partner];
}

/// Does this mix suit the field's water? Rainfed fields need rainfed mixes.
bool fitsWater(Intercrop i, String? waterSource) {
  if (waterSource == null || i.water == 'both') return true;
  final rainfed = waterSource == 'rainfed';
  return rainfed ? i.water == 'rainfed' : i.water == 'irrigated' || i.water == 'both';
}
