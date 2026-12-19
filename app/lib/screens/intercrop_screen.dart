import 'package:flutter/material.dart';

import '../i18n.dart';
import '../intercrops.dart';
import '../models.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';

// Colours for the crops in a mix: main crop, partner, third crop.
const _cropColors = [AppColors.turmeric, AppColors.good, AppColors.rain];

String cropName(String key) => L.t('crop_$key');

/// Which crops can share this field at the same time, in what row pattern,
/// and how the field's area would split between them.
class IntercropScreen extends StatefulWidget {
  final String fieldId;
  const IntercropScreen({super.key, required this.fieldId});

  @override
  State<IntercropScreen> createState() => _IntercropScreenState();
}

class _IntercropScreenState extends State<IntercropScreen> {
  late Future<FarmField> _field = Api.field(widget.fieldId);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(L.t('intercropTitle')),
            Text(
              L.t('intercropSub'),
              style: const TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
      body: AsyncView<FarmField>(
        future: _field,
        initialData: Api.cachedField(widget.fieldId),
        onRetry: () => setState(() { _field = Api.field(widget.fieldId); }),
        builder: _body,
      ),
    );
  }

  Widget _body(FarmField f) {
    final mine = intercropsFor(f.crop);
    final others = intercrops.where((i) => !mine.contains(i)).toList();
    // Mixes that suit the field's water first.
    mine.sort((a, b) => (fitsWater(b, f.waterSource) ? 1 : 0) - (fitsWater(a, f.waterSource) ? 1 : 0));

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        HeroCard(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.grass, color: AppColors.turmeric, size: 30),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                L.t('intercropIntro'),
                style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.4),
              ),
            ),
          ]),
        ),
        if (mine.isEmpty) ...[
          const SizedBox(height: 12),
          Text(L.t('noMainCrop'), style: const TextStyle(color: AppColors.muted)),
        ] else ...[
          SectionTitle(L.f('mixesFor', {'crop': cropName(intercropKey(f.crop))})),
          for (final i in mine) ...[
            _MixCard(mix: i, field: f, fits: fitsWater(i, f.waterSource)),
            const SizedBox(height: 10),
          ],
        ],
        SectionTitle(L.t('otherSystems')),
        for (final i in others) ...[
          _MixCard(mix: i, field: null, fits: false),
          const SizedBox(height: 10),
        ],
        Text(L.t('intercropNote'), style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4)),
      ],
    );
  }
}

class _MixCard extends StatelessWidget {
  final Intercrop mix;
  final FarmField? field; // set when the mix is for this field's crop
  final bool fits;
  const _MixCard({required this.mix, required this.field, required this.fits});

  @override
  Widget build(BuildContext context) {
    final a = mix.mainRows, b = mix.partnerRows;
    final waterLabel = switch (mix.water) {
      'rainfed' => L.t('forRainfed'),
      'irrigated' => L.t('forIrrigated'),
      _ => L.t('forBoth'),
    };

    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          mix.crops.map(cropName).join(' + '),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          Pill.neutral(L.f('nCrops', {'n': mix.cropCount})),
          if (a != null && b != null) Pill.warn(L.f('rowsRatio', {'a': a, 'b': b})),
          if (mix.layout == 'bund') Pill.warn(L.t('bundCrop')),
          if (mix.layout == 'separate') Pill.warn(L.t('separateRows')),
          Pill.neutral(waterLabel),
          if (fits && field != null) Pill(L.t('fitsYourField')),
        ]),
        const SizedBox(height: 10),
        if (a != null && b != null) ...[
          Text(L.t('rowPattern'), style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
          const SizedBox(height: 4),
          _RowPattern(a: a, b: b),
          const SizedBox(height: 6),
        ],
        Wrap(spacing: 12, runSpacing: 4, children: [
          for (var i = 0; i < mix.crops.length; i++)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: _cropColors[i], borderRadius: BorderRadius.circular(3)),
              ),
              const SizedBox(width: 5),
              Text(cropName(mix.crops[i]), style: const TextStyle(fontSize: 13)),
            ]),
        ]),
        const SizedBox(height: 10),
        Text(L.t('ic_${mix.id}'), style: const TextStyle(fontSize: 14, height: 1.4)),
        if (field != null && a != null && b != null) ...[
          const SizedBox(height: 8),
          _areaSplit(field!, a, b),
        ],
        const SizedBox(height: 6),
        Text(
          '${L.t('source')}: ${mix.source}',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ]),
    );
  }

  /// Roughly how the field divides, from the share of rows (row spacing differs a little).
  Widget _areaSplit(FarmField f, int a, int b) {
    final main = f.areaAcres * a / (a + b);
    final other = f.areaAcres - main;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.goodSoft, borderRadius: BorderRadius.circular(12)),
      child: Text(
        L.f('areaSplit', {
          'acres': soilNumber(f.areaAcres),
          'main': main.toStringAsFixed(2),
          'c1': cropName(mix.crops[0]),
          'other': other.toStringAsFixed(2),
          'c2': cropName(mix.crops[1]),
        }),
        style: const TextStyle(fontSize: 13.5, height: 1.35),
      ),
    );
  }
}

/// One repeat of the row ratio, shown twice: e.g. 6 cotton rows then 1 red gram row.
class _RowPattern extends StatelessWidget {
  final int a, b;
  const _RowPattern({required this.a, required this.b});

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (var r = 0; r < 2; r++) ...[
        for (var i = 0; i < a; i++) _cropColors[0],
        for (var i = 0; i < b; i++) _cropColors[1],
      ],
    ];
    return SizedBox(
      height: 34,
      child: Row(children: [
        for (final c in rows) ...[
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
            ),
          ),
          const SizedBox(width: 3),
        ],
      ]),
    );
  }
}
