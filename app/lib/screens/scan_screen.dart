import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../i18n.dart';
import '../models.dart';
import '../services/api.dart';
import '../services/leaf_model.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'scan_result_screen.dart';

const _maxPhotos = 5;

class ScanScreen extends StatefulWidget {
  /// Field to link the check to, e.g. when opened from a field's leaf check history.
  final String? fieldId;
  const ScanScreen({super.key, this.fieldId});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _picker = ImagePicker();
  final _photos = <Uint8List>[];
  List<FarmField> _fields = [];
  late Future<List<LeafScan>> _history = Api.scans();
  String _crop = 'rice';
  String _fieldId = ''; // '' = not linked to a field
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadFields();
    Api.scansChanged.addListener(_reloadHistory);
  }

  @override
  void dispose() {
    Api.scansChanged.removeListener(_reloadHistory);
    super.dispose();
  }

  // A check was saved or deleted somewhere (e.g. from its result screen).
  void _reloadHistory() {
    setState(() {
      _history = Api.scans();
    });
  }

  // The tab stays alive, so a later "/scan?field=..." arrives here.
  @override
  void didUpdateWidget(ScanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final id = widget.fieldId;
    if (id != null && id != oldWidget.fieldId) _useField(id);
  }

  Future<void> _loadFields() async {
    try {
      final fields = await Api.fields();
      if (!mounted) return;
      setState(() {
        _fields = fields;
        _useField(widget.fieldId ?? '');
        if (_fieldId.isEmpty && fields.isNotEmpty) _useField(fields.first.id);
      });
    } catch (_) {
      // Offline: the check still works without a field.
    }
  }

  /// Links the check to field [id] and picks its crop, if that field is loaded.
  void _useField(String id) {
    for (final f in _fields) {
      if (f.id != id) continue;
      _fieldId = id;
      final crop = f.crop;
      if (crop != null && scanCropChoices.contains(crop)) _crop = crop;
    }
  }

  Future<void> _addPhoto(ImageSource source) async {
    try {
      if (source == ImageSource.camera) {
        final file = await _picker.pickImage(
          source: source,
          maxWidth: 1280,
          imageQuality: 85,
        );
        if (file == null) return;
        final bytes = await file.readAsBytes();
        setState(() => _photos.add(bytes));
      } else {
        final files = await _picker.pickMultiImage(
          maxWidth: 1280,
          imageQuality: 85,
        );
        final room = _maxPhotos - _photos.length;
        final picked = <Uint8List>[];
        for (final f in files.take(room)) {
          picked.add(await f.readAsBytes());
        }
        setState(() => _photos.addAll(picked));
      }
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    }
  }

  Future<void> _check() async {
    setState(() => _busy = true);
    final photos = List<Uint8List>.from(_photos);
    try {
      LeafPrediction? phone;
      try {
        phone = await LeafModel.predict(_crop, photos);
      } catch (e) {
        debugPrint('Leaf model failed: $e');
      }

      LeafScan scan;
      try {
        final paths = await Api.uploadLeafPhotos(photos);
        final res = await Api.diagnose(
          crop: _crop,
          paths: paths,
          cnn: phone?.toJson(),
          fieldId: _fieldId.isEmpty ? null : _fieldId,
        );
        scan = LeafScan.fromResponse(res, _crop, paths);
      } catch (e) {
        // No internet (or server down): fall back to the phone model.
        if (phone == null) rethrow;
        scan = LeafScan(
          crop: _crop,
          label: phone.label,
          confidence: phone.confidence,
          status: phone.confidence >= 0.8 ? 'ok' : 'needs_expert',
          basis: 'phone_model_only',
          createdAt: DateTime.now(),
          phoneOnly: true,
        );
      }

      if (!mounted) return;
      await context.push(
        '/scan-result',
        extra: ScanResultArgs(scan, photos: photos),
      );
      if (!mounted) return;
      setState(() {
        _photos.clear();
        _history = Api.scans();
      });
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _fieldName {
    for (final f in _fields) {
      if (f.id == _fieldId) return f.name;
    }
    return L.t('noField');
  }

  /// One sheet for both choices, so the screen stays short (design: a single selector row).
  Future<void> _pickCropAndField() async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true, // cover the bottom bar
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (sheet, setSheet) {
          void update(VoidCallback change) {
            setState(change);
            setSheet(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionTitle(L.t('whichCrop')),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in scanCropChoices)
                        ChoiceChip(
                          label: Text(cap(c)),
                          selected: _crop == c,
                          onSelected: (_) => update(() => _crop = c),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    LeafModel.supports(_crop) ? L.t('worksOffline') : L.t('cropNotInModel'),
                    style: const TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                  if (_fields.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SectionTitle(L.t('linkField')),
                    for (final id in ['', for (final f in _fields) f.id])
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _fieldId == id ? Icons.radio_button_checked : Icons.radio_button_off,
                          color: _fieldId == id ? AppColors.good : AppColors.muted,
                        ),
                        title: Text(id.isEmpty ? L.t('noField') : _fields.firstWhere((f) => f.id == id).name),
                        onTap: () => update(() => _fieldId = id),
                      ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.pop(sheet),
                    child: Text(L.t('done')),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final supported = LeafModel.supports(_crop);
    final full = _photos.length >= _maxPhotos;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(L.t('leafCheck')),
            Text(
              '${L.alt('leafCheck')} · ${L.t('upTo5')}',
              style: const TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: supported ? Pill(L.t('worksOffline')) : Pill.neutral(L.t('aiOnly')),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, 4, 20, bottomGap(context, 28)),
        children: [
          _CropFieldButton(
            crop: cap(_crop),
            field: _fieldName,
            onTap: _busy ? null : _pickCropAndField,
          ),
          if (!supported) ...[
            const SizedBox(height: 6),
            Text(
              L.t('cropNotInModel'),
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 12),
          _DropZone(
            onCamera: full || _busy ? null : () => _addPhoto(ImageSource.camera),
            onGallery: full || _busy ? null : () => _addPhoto(ImageSource.gallery),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Text(
              L.f('photosOf', {'n': _photos.length}),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const Spacer(),
            Text(
              L.t('moreIsBetter'),
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ]),
          const SizedBox(height: 8),
          _PhotoSlots(
            photos: _photos,
            onRemove: _busy ? null : (i) => setState(() => _photos.removeAt(i)),
            onAdd: full || _busy ? null : () => _addPhoto(ImageSource.camera),
          ),
          const SizedBox(height: 12),
          const _Tips(),
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: AppColors.turmeric,
              foregroundColor: AppColors.soil,
              textStyle: const TextStyle(
                fontFamily: AppFonts.body,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            onPressed: _photos.isEmpty || _busy ? null : _check,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.search),
            label: Text(_busy ? L.t('checking') : L.both('checkLeaf')),
          ),
          const SizedBox(height: 24),
          Row(children: [
            Expanded(child: SectionTitle(L.t('pastScans'))),
            // Full history: photos, field names, swipe to delete.
            TextButton(
              onPressed: () => context.push('/scans'),
              child: Text(L.t('seeAll')),
            ),
          ]),
          FutureBuilder<List<LeafScan>>(
            future: _history,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              final scans = snap.data ?? [];
              if (scans.isEmpty) {
                return Text(
                  L.t('noScans'),
                  style: const TextStyle(color: AppColors.muted),
                );
              }
              return Column(children: [
                for (final s in scans.take(3)) _HistoryTile(scan: s),
              ]);
            },
          ),
        ],
      ),
    );
  }
}

/// "Rice · South Field ▾" — opens the crop and field sheet.
class _CropFieldButton extends StatelessWidget {
  final String crop;
  final String field;
  final VoidCallback? onTap;
  const _CropFieldButton({required this.crop, required this.field, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Row(children: [
            const SizedBox(width: 14),
            const Icon(Icons.eco_outlined, size: 20, color: AppColors.good),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: crop, style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: ' · $field'),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, color: AppColors.ink),
              ),
            ),
            const Icon(Icons.expand_more, color: AppColors.muted),
            const SizedBox(width: 10),
          ]),
        ),
      ),
    );
  }
}

/// Big dashed area: tap to open the camera, or the link below for the gallery.
class _DropZone extends StatelessWidget {
  final VoidCallback? onCamera;
  final VoidCallback? onGallery;
  const _DropZone({required this.onCamera, required this.onGallery});

  @override
  Widget build(BuildContext context) {
    final enabled = onCamera != null;
    return CustomPaint(
      foregroundPainter: DashedBorderPainter(color: const Color(0xFF8A948D), width: 2.5, radius: 22),
      child: Material(
        color: const Color(0xFFF7F7F3),
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onCamera,
          child: SizedBox(
            height: 200,
            child: Opacity(
              opacity: enabled ? 1 : 0.45,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: AppColors.turmeric,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Icon(Icons.photo_camera_outlined, size: 34, color: AppColors.soil),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    L.t('takePhoto'),
                    style: const TextStyle(
                      fontFamily: AppFonts.heading,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.muted,
                      minimumSize: const Size(0, 36),
                      textStyle: const TextStyle(
                        fontFamily: AppFonts.body,
                        fontSize: 14,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                    onPressed: onGallery,
                    child: Text(L.t('orGallery')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Five square slots: photos taken so far, then dashed empty slots.
class _PhotoSlots extends StatelessWidget {
  final List<Uint8List> photos;
  final void Function(int index)? onRemove;
  final VoidCallback? onAdd;
  const _PhotoSlots({required this.photos, required this.onRemove, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      for (var i = 0; i < _maxPhotos; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: AspectRatio(
            aspectRatio: 1,
            child: i < photos.length ? _filled(i) : _empty(i == photos.length),
          ),
        ),
      ],
    ]);
  }

  Widget _filled(int i) => Stack(fit: StackFit.expand, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(photos[i], fit: BoxFit.cover),
        ),
        if (onRemove != null)
          Positioned(
            top: 3,
            right: 3,
            child: GestureDetector(
              onTap: () => onRemove!(i),
              child: const CircleAvatar(
                radius: 11,
                backgroundColor: Colors.black54,
                child: Icon(Icons.close, size: 13, color: Colors.white),
              ),
            ),
          ),
      ]);

  Widget _empty(bool next) => CustomPaint(
        painter: DashedBorderPainter(color: AppColors.line, width: 2, radius: 12, dash: 5),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: next ? onAdd : null,
          child: next && onAdd != null
              ? const Icon(Icons.add, color: AppColors.muted)
              : const SizedBox.shrink(),
        ),
      );
}

class _Tips extends StatelessWidget {
  const _Tips();

  @override
  Widget build(BuildContext context) {
    Widget tip(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Icon(icon, size: 18, color: AppColors.good),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
          ]),
        );

    return AppCard(
      child: Column(children: [
        tip(Icons.wb_sunny_outlined, L.t('tipLight')),
        tip(Icons.crop_free, L.t('tipFrame')),
        tip(Icons.flip, L.t('tipSides')),
      ]),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final LeafScan scan;
  const _HistoryTile({required this.scan});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        onTap: () => context.push('/scan-result', extra: ScanResultArgs(scan)),
        child: Row(children: [
          Icon(
            scan.isHealthy ? Icons.eco : Icons.coronavirus_outlined,
            color: scan.isHealthy ? AppColors.good : AppColors.warn,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  scan.diseaseName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${cap(scan.crop)} · ${shortDate(scan.createdAt)}',
                  style: const TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              ],
            ),
          ),
          statusPill(scan.status),
        ]),
      ),
    );
  }
}
