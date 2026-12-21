import 'package:flutter/material.dart';

import '../i18n.dart';
import '../models.dart';
import '../theme.dart';
import 'common.dart';

/// Bottom sheet that asks for a field's name, crop, season, soil and water source.
/// Returns a map ready for the `fields` table, or null if cancelled.
Future<Map<String, dynamic>?> showFieldForm(BuildContext context, {FarmField? initial}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: _FieldForm(initial: initial),
    ),
  );
}

class _FieldForm extends StatefulWidget {
  final FarmField? initial;
  const _FieldForm({this.initial});
  @override
  State<_FieldForm> createState() => _FieldFormState();
}

class _FieldFormState extends State<_FieldForm> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late String? _crop = widget.initial?.crop;
  // Not chosen by the farmer: the season always follows today's date.
  final _season = seasonFor(DateTime.now());
  late String? _soil = widget.initial?.soilType;
  late String? _water = widget.initial?.waterSource;

  Widget _drop(String label, String? value, List<String> options, ValueChanged<String?> onChanged) =>
      LabeledDropdown<String>(label: label, value: value, options: options, display: cap, onChanged: onChanged);

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          TextField(controller: _name, decoration: InputDecoration(labelText: L.t('fieldName'), hintText: 'South Field')),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _drop(L.t('crop'), _crop, cropChoices, (v) => setState(() => _crop = v))),
            const SizedBox(width: 10),
            Expanded(
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: L.t('season'),
                  contentPadding: const EdgeInsets.fromLTRB(14, 9, 8, 9),
                ),
                child: Text(cap(_season), style: const TextStyle(fontSize: 16)),
              ),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              L.t('seasonAuto'),
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _drop(L.t('soil'), _soil, soilChoices, (v) => setState(() => _soil = v))),
            const SizedBox(width: 10),
            Expanded(child: _drop(L.t('water'), _water, waterChoices, (v) => setState(() => _water = v))),
          ]),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              final name = _name.text.trim();
              Navigator.pop(context, {
                'name': name.isEmpty ? 'My field' : name,
                'crop': _crop,
                'season': _season,
                'soil_type': _soil,
                'water_source': _water,
              });
            },
            child: Text(L.t('save')),
          ),
        ]),
      );
}
