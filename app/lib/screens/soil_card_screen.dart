import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';
import '../models.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String monthYear(DateTime d) => '${_months[d.month - 1]} ${d.year}';

String soilLabel(SoilParam p) => L.t('soil_${p.key}');

/// Pill colours for a rating tone.
(Color, Color) toneColors(Tone t) => switch (t) {
      Tone.bad => (AppColors.badSoft, AppColors.bad),
      Tone.warn => (AppColors.warnSoft, AppColors.warn),
      Tone.good => (AppColors.goodSoft, AppColors.good),
      Tone.plain => (const Color(0xFFE4E7DF), const Color(0xFF3D4A42)),
    };

enum _Mode { photo, pdf, type }

/// Add or update a field's Soil Health Card: read it from a photo or PDF (Gemini),
/// or type the values. The farmer checks every value before it is saved.
class SoilCardScreen extends StatefulWidget {
  final String fieldId;
  const SoilCardScreen({super.key, required this.fieldId});

  @override
  State<SoilCardScreen> createState() => _SoilCardScreenState();
}

class _SoilCardScreenState extends State<SoilCardScreen> {
  _Mode _mode = _Mode.photo;
  String _fieldName = '';
  final _values = <String, double>{};
  final _unsure = <String>{}; // values Gemini could not read clearly
  DateTime? _testDate;
  String? _cardPath;
  String? _readFrom; // 'photo', 'pdf', 'saved' or null
  bool _loading = true;
  bool _reading = false;
  bool _saving = false;
  bool _checked = false;
  bool _dirty = false; // anything changed since the last save

  @override
  void initState() {
    super.initState();
    _fieldName = Api.cachedField(widget.fieldId)?.name ?? '';
    _load();
  }

  Future<void> _load() async {
    try {
      if (_fieldName.isEmpty) {
        final f = await Api.field(widget.fieldId);
        if (mounted) setState(() => _fieldName = f.name);
      }
      final saved = await Api.latestSoilTest(widget.fieldId);
      if (!mounted || saved == null) return;
      setState(() {
        _values.addAll(saved.values);
        _testDate = saved.testDate;
        _readFrom = 'saved';
        _mode = _Mode.type;
        _checked = true;
      });
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ---------- reading a card ----------

  Future<ImageSource?> _askSource() => showModalBottomSheet<ImageSource>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(L.t('coverName'), style: const TextStyle(color: AppColors.muted, fontSize: 13.5)),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(L.t('takePhoto')),
              onTap: () => Navigator.pop(sheet, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(L.t('gallery')),
              onTap: () => Navigator.pop(sheet, ImageSource.gallery),
            ),
            const SizedBox(height: 8),
          ]),
        ),
      );

  Future<void> _read({required bool pdf}) async {
    Uint8List? bytes;
    try {
      if (pdf) {
        final res = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pdf'],
          withData: true,
        );
        bytes = res?.files.single.bytes;
      } else {
        final source = await _askSource();
        if (source == null) return;
        final file = await ImagePicker().pickImage(source: source, maxWidth: 2000, imageQuality: 90);
        bytes = await file?.readAsBytes();
      }
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
      return;
    }
    if (bytes == null || !mounted) return;
    if (bytes.length > 10 * 1024 * 1024) {
      showSnack(context, 'File is too big. Use a photo or a PDF under 10 MB.');
      return;
    }

    setState(() {
      _mode = pdf ? _Mode.pdf : _Mode.photo;
      _reading = true;
    });
    try {
      final path = await Api.uploadSoilCard(bytes, pdf: pdf);
      final res = await Api.readSoilCard(path);
      final found = ((res['values'] as Map?) ?? const {}).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _cardPath = path;
        _readFrom = pdf ? 'pdf' : 'photo';
        _values.clear();
        _unsure.clear();
        for (final e in found.entries) {
          final v = (e.value as Map).cast<String, dynamic>();
          _values[e.key] = (v['value'] as num).toDouble();
          if (v['sure'] == false) _unsure.add(e.key);
        }
        _testDate = DateTime.tryParse('${res['test_date'] ?? ''}') ?? _testDate;
        _checked = false;
        _dirty = true;
      });
      if (found.isEmpty) showSnack(context, 'No values found on the card. Tap a box to type them.');
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  // ---------- editing ----------

  Future<void> _editValue(SoilParam p) async {
    final result = await showDialog<({double? value})>(
      context: context,
      builder: (_) => _ValueDialog(param: p, current: _values[p.key]),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (result.value == null) {
        _values.remove(p.key);
      } else {
        _values[p.key] = result.value!;
      }
      _unsure.remove(p.key); // the farmer has now checked this one
      _dirty = true;
      _checked = false;
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _testDate ?? now,
      firstDate: DateTime(2015),
      lastDate: now,
      helpText: L.t('setTestDate'),
    );
    if (picked == null) return;
    setState(() {
      _testDate = picked;
      _dirty = true;
    });
  }

  // ---------- saving ----------

  bool get _canSave =>
      _checked && _dirty && _unsure.isEmpty && _values.isNotEmpty && !_reading && !_saving;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await Api.saveSoilTest(
        fieldId: widget.fieldId,
        values: Map.of(_values),
        ratings: {
          for (final p in soilParams)
            if (_values[p.key] != null) p.key: p.rate(_values[p.key]!).code,
        },
        testDate: _testDate,
        cardPath: _cardPath,
      );
      if (!mounted) return;
      showSnack(context, L.t('soilSaved'));
      context.canPop() ? context.pop(true) : context.go('/fields/${widget.fieldId}');
    } catch (e) {
      if (mounted) showSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ---------- layout ----------

  String get _subtitle {
    if (_reading) return L.t('readingCard');
    final from = switch (_readFrom) {
      'photo' => L.t('readPhoto'),
      'pdf' => L.t('readPdf'),
      'saved' => L.t('savedCard'),
      _ => L.t('soilStart'),
    };
    final date = _testDate == null ? L.t('setTestDate') : '${L.t('tested')} ${monthYear(_testDate!)}';
    return '$from · $date';
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkStatusBar,
      child: Scaffold(
        body: SafeArea(
          child: CustomScrollView(slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              sliver: SliverList.list(children: [
                _header(),
                const SizedBox(height: 12),
                Text(
                  L.t('addSoilCard'),
                  style: const TextStyle(
                    fontFamily: AppFonts.heading,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                Text(
                  L.alt('addSoilCard'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFF3D4A42)),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  _modeButton(_Mode.photo, Icons.photo_camera_outlined, L.t('modePhoto'), () => _read(pdf: false)),
                  const SizedBox(width: 8),
                  _modeButton(_Mode.pdf, Icons.upload_outlined, L.t('modePdf'), () => _read(pdf: true)),
                  const SizedBox(width: 8),
                  _modeButton(_Mode.type, Icons.keyboard_outlined, L.t('modeType'), () => setState(() => _mode = _Mode.type)),
                ]),
                const SizedBox(height: 16),
                _sectionHeader(),
                const SizedBox(height: 8),
                if (_loading || _reading) ...[
                  const LinearProgressIndicator(minHeight: 3),
                  const SizedBox(height: 8),
                ],
                _grid(),
                const SizedBox(height: 10),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _values.isEmpty ? null : () => setState(() => _checked = !_checked),
                  child: Row(children: [
                    Checkbox(
                      value: _checked,
                      activeColor: AppColors.soil,
                      onChanged: _values.isEmpty ? null : (v) => setState(() => _checked = v ?? false),
                    ),
                    Expanded(
                      child: Text(
                        L.t('iChecked'),
                        style: const TextStyle(fontSize: 14, color: Color(0xFF3D4A42)),
                      ),
                    ),
                  ]),
                ),
              ]),
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(children: [
                  const Spacer(),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      backgroundColor: AppColors.turmeric,
                      foregroundColor: AppColors.ink,
                      textStyle: const TextStyle(fontFamily: AppFonts.body, fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    onPressed: _canSave ? _save : null,
                    icon: _saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check),
                    label: Text(L.both('confirmSave')),
                  ),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: () => launchUrl(
                      Uri.parse('https://soilhealth.dac.gov.in'),
                      mode: LaunchMode.externalApplication,
                    ),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '${L.t('noCardFree')} '),
                        const TextSpan(
                          text: 'soilhealth.dac.gov.in',
                          style: TextStyle(fontWeight: FontWeight.w700, decoration: TextDecoration.underline),
                        ),
                      ]),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.muted),
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _header() => Row(children: [
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppColors.line),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => context.canPop() ? context.pop() : context.go('/fields/${widget.fieldId}'),
            child: const SizedBox(
              width: 44,
              height: 44,
              child: Icon(Icons.chevron_left, semanticLabel: 'Back'),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            _fieldName,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.muted),
          ),
        ),
      ]);

  Widget _modeButton(_Mode mode, IconData icon, String label, VoidCallback onTap) {
    final selected = _mode == mode;
    return Expanded(
      child: Material(
        color: selected ? AppColors.soil : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: selected ? BorderSide.none : const BorderSide(color: AppColors.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _reading || _saving ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
            child: Column(children: [
              Icon(icon, color: selected ? AppColors.turmeric : AppColors.ink),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppColors.ink,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _sectionHeader() {
    final left = Expanded(
      child: InkWell(
        onTap: _reading ? null : _pickDate,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            L.t('checkEach'),
            style: const TextStyle(fontFamily: AppFonts.heading, fontSize: 17, fontWeight: FontWeight.w800),
          ),
          Text(_subtitle, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        ]),
      ),
    );
    Widget? pill;
    if (_unsure.isNotEmpty) {
      pill = Pill.warn(L.f('toConfirm', {'n': _unsure.length}));
    } else if (_values.isNotEmpty && !_reading) {
      pill = Pill(L.t('allChecked'));
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [left, if (pill != null) pill]);
  }

  /// Twelve boxes, three to a row, in the same order as the card.
  Widget _grid() {
    final rows = <Widget>[];
    for (var i = 0; i < soilParams.length; i += 3) {
      if (i > 0) rows.add(const SizedBox(height: 8));
      rows.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var j = i; j < i + 3; j++) ...[
            if (j > i) const SizedBox(width: 8),
            Expanded(child: _tile(soilParams[j])),
          ],
        ]),
      ));
    }
    return Column(children: rows);
  }

  Widget _tile(SoilParam p) {
    final value = _values[p.key];
    final unsure = _unsure.contains(p.key);
    final unit = p.unit.isEmpty ? '' : ' ${p.unit}';

    final String text;
    final Widget pill;
    if (value == null) {
      text = '—';
      pill = _smallPill(L.t('add'), const Color(0xFFE4E7DF), const Color(0xFF3D4A42));
    } else if (unsure) {
      text = '${soilNumber(value)}$unit?';
      pill = _smallPill(L.t('confirm'), Colors.white, AppColors.warn);
    } else {
      final r = p.rate(value);
      final (bg, fg) = toneColors(r.tone);
      text = '${soilNumber(value)}$unit';
      pill = _smallPill(L.t('rate_${r.code}'), bg, fg);
    }

    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          soilLabel(p),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: unsure ? const Color(0xFF3D4A42) : AppColors.muted),
        ),
        const SizedBox(height: 2),
        Text(
          text,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: value == null ? AppColors.muted : AppColors.ink,
          ),
        ),
        const SizedBox(height: 3),
        pill,
      ]),
    );

    final tile = Material(
      color: unsure ? AppColors.turmericSoft : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: unsure ? BorderSide.none : const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _reading || _saving ? null : () => _editValue(p),
        child: body,
      ),
    );
    if (!unsure) return tile;
    return CustomPaint(
      foregroundPainter: DashedBorderPainter(color: AppColors.warn, width: 2, radius: 14, dash: 5),
      child: tile,
    );
  }

  Widget _smallPill(String text, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
      );
}

/// Type or correct one value. Returns (value: null) to clear it.
class _ValueDialog extends StatefulWidget {
  final SoilParam param;
  final double? current;
  const _ValueDialog({required this.param, required this.current});

  @override
  State<_ValueDialog> createState() => _ValueDialogState();
}

class _ValueDialogState extends State<_ValueDialog> {
  late final _ctrl = TextEditingController(
    text: widget.current == null ? '' : soilNumber(widget.current!),
  );
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final v = double.tryParse(_ctrl.text.trim().replaceAll(',', '.'));
    if (v == null || v < 0) {
      setState(() => _error = L.t('notANumber'));
      return;
    }
    Navigator.pop(context, (value: v));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(soilLabel(widget.param)),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        decoration: InputDecoration(
          suffixText: widget.param.unit,
          helperText: L.t('enterValue'),
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        if (widget.current != null)
          TextButton(
            onPressed: () => Navigator.pop(context, (value: null)),
            child: Text(L.t('clear'), style: const TextStyle(color: AppColors.bad)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(L.t('cancel'))),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: _submit,
          child: Text(L.t('save')),
        ),
      ],
    );
  }
}
