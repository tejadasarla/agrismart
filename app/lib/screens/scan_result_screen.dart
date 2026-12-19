import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../models.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ScanResultArgs {
  final LeafScan scan;
  final List<Uint8List> photos; // empty when opened from history
  ScanResultArgs(this.scan, {this.photos = const []});
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String shortDate(DateTime? d) {
  if (d == null) return '';
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final min = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${_months[d.month - 1]}, $hour:$min ${d.hour < 12 ? 'am' : 'pm'}';
}

Widget statusPill(String status) => switch (status) {
      'ok' => Pill(L.t('statusOk')),
      'reviewed' => Pill(L.t('statusReviewed')),
      'low_confidence' => Pill.warn(L.t('statusLow')),
      _ => Pill.bad(L.t('statusExpert')),
    };

class ScanResultScreen extends StatelessWidget {
  final ScanResultArgs? args;
  const ScanResultScreen({super.key, required this.args});

  @override
  Widget build(BuildContext context) {
    final a = args;
    if (a == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(L.t('noScans'))),
      );
    }
    final scan = a.scan;

    return Scaffold(
      appBar: AppBar(title: const PageTitle('checkResult')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: [
          _Summary(scan: scan),
          const SizedBox(height: 12),
          _Sources(scan: scan),
          const SizedBox(height: 12),
          if (a.photos.isNotEmpty)
            _LocalPhotos(photos: a.photos)
          else if (scan.imagePaths.isNotEmpty)
            _StoredPhotos(paths: scan.imagePaths),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${a.photos.isNotEmpty ? a.photos.length : scan.imagePaths.length} '
              '${L.t('photosCount')} · ${shortDate(scan.createdAt)}',
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ),
          if (scan.phoneOnly) _note(Icons.wifi_off, L.t('phoneOnlyHint')),
          if (scan.retakePhotos)
            _note(Icons.photo_camera_outlined, L.t('retakeHint')),
          if (scan.alternative != null)
            _note(
              Icons.compare_arrows,
              '${L.t('otherOpinion')}: ${scan.alternative}',
            ),
          if (scan.explanation != null) ...[
            const SizedBox(height: 14),
            Text(
              scan.explanation!,
              style: const TextStyle(fontSize: 15.5, height: 1.4),
            ),
          ],
          if (scan.steps.isNotEmpty) ...[
            const SizedBox(height: 10),
            SectionTitle(L.t('whatToDo')),
            AppCard(
              child: Column(children: [
                for (var i = 0; i < scan.steps.length; i++)
                  _Step(number: i + 1, text: scan.steps[i]),
              ]),
            ),
          ],
          if (scan.expertNote != null) ...[
            const SizedBox(height: 10),
            SectionTitle(L.t('expertNote')),
            AppCard(
              color: AppColors.goodSoft,
              child: Text(scan.expertNote!),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            L.t('disclaimer'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  Widget _note(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: AppCard(
          color: AppColors.warnSoft,
          child: Row(children: [
            Icon(icon, color: AppColors.warn),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
          ]),
        ),
      );
}

class _Summary extends StatelessWidget {
  final LeafScan scan;
  const _Summary({required this.scan});

  @override
  Widget build(BuildContext context) {
    final details = [
      cap(scan.crop),
      if (scan.severity != null && scan.severity != 'none') cap(scan.severity),
    ].join(' · ');

    return HeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                L.t('mostLikely'),
                style: const TextStyle(
                  color: AppColors.turmeric,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                ),
              ),
            ),
            statusPill(scan.status),
          ]),
          const SizedBox(height: 6),
          Text(
            scan.diseaseName,
            style: const TextStyle(
              fontSize: 28,
              fontFamily: AppFonts.heading, fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            details,
            style: const TextStyle(color: AppColors.onSoilMuted, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

// Shows which of the two checks were used and what each said.
class _Sources extends StatelessWidget {
  final LeafScan scan;
  const _Sources({required this.scan});

  @override
  Widget build(BuildContext context) {
    final phone = scan.confidence == null
        ? L.t('notUsed')
        : '${(scan.confidence! * 100).round()}%';

    final String gemini;
    if (scan.phoneOnly || scan.basis == 'phone_model_only') {
      gemini = L.t('notUsed');
    } else if (scan.alternative != null) {
      gemini = L.t('disagrees');
    } else if (scan.confidence == null) {
      gemini = scan.diseaseName;
    } else {
      gemini = L.t('agrees');
    }

    return Row(children: [
      Expanded(child: StatTile(L.t('phoneModel'), phone)),
      const SizedBox(width: 8),
      Expanded(child: StatTile(L.t('geminiVision'), gemini)),
    ]);
  }
}

class _Step extends StatelessWidget {
  final int number;
  final String text;
  const _Step({required this.number, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 12,
              backgroundColor: AppColors.turmericSoft,
              child: Text(
                '$number',
                style: const TextStyle(fontSize: 12, color: AppColors.ink),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(fontSize: 15, height: 1.35),
              ),
            ),
          ],
        ),
      );
}

class _LocalPhotos extends StatelessWidget {
  final List<Uint8List> photos;
  const _LocalPhotos({required this.photos});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 84,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: photos.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(
              photos[i],
              width: 84,
              height: 84,
              fit: BoxFit.cover,
            ),
          ),
        ),
      );
}

class _StoredPhotos extends StatelessWidget {
  final List<String> paths;
  const _StoredPhotos({required this.paths});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 84,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: paths.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: FutureBuilder<String>(
              future: Api.leafPhotoUrl(paths[i]),
              builder: (_, snap) => snap.hasData
                  ? Image.network(
                      snap.data!,
                      width: 84,
                      height: 84,
                      fit: BoxFit.cover,
                    )
                  : Container(
                      width: 84,
                      height: 84,
                      color: const Color(0xFFE4E7DF),
                    ),
            ),
          ),
        ),
      );
}
