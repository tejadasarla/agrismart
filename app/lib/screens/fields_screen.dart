import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../i18n.dart';
import '../models.dart';
import '../services/api.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/field_thumb.dart';

class FieldsScreen extends StatefulWidget {
  const FieldsScreen({super.key});
  @override
  State<FieldsScreen> createState() => _FieldsScreenState();
}

class _FieldsScreenState extends State<FieldsScreen> {
  late Future<List<FarmField>> _fields = Api.fields();
  int _version = 0;

  void _reload() => setState(() {
        _version++;
        _fields = Api.fields();
      });

  @override
  void initState() {
    super.initState();
    Api.fieldsChanged.addListener(_reload);
  }

  @override
  void dispose() {
    Api.fieldsChanged.removeListener(_reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const PageTitle('myFields'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: () => context.push('/draw'),
                icon: const Icon(Icons.add),
                label: Text(L.t('addField')),
              ),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: () async => _reload(),
          child: AsyncView<List<FarmField>>(
            key: ValueKey(_version),
            future: _fields,
            initialData: Api.cachedFields,
            onRetry: _reload,
            builder: (fields) {
              if (fields.isEmpty) {
                return ListView(
                  padding: EdgeInsets.fromLTRB(20, 20, 20, bottomGap(context)),
                  children: [AppCard(child: Text(L.t('noFields')))],
                );
              }
              final total = fields.fold<double>(0, (s, f) => s + f.areaAcres);
              return ListView(padding: EdgeInsets.fromLTRB(20, 4, 20, bottomGap(context)), children: [
                Wrap(spacing: 8, children: [
                  Pill.neutral('${fields.length} fields'),
                  Pill.neutral('${total.toStringAsFixed(2)} acres'),
                ]),
                const SizedBox(height: 12),
                for (final f in fields) ...[
                  AppCard(
                    padding: const EdgeInsets.all(12),
                    onTap: () => context.push('/fields/${f.id}'),
                    child: Row(children: [
                      FieldMapThumb(points: f.boundary, width: 84, height: 84),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(f.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                          Text(f.summary, style: const TextStyle(fontSize: 14, color: Color(0xFF3D4A42))),
                          Text('${cap(f.soilType)} soil · ${cap(f.waterSource)}', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                        ]),
                      ),
                      const Icon(Icons.chevron_right, color: AppColors.muted),
                    ]),
                  ),
                  const SizedBox(height: 10),
                ],
              ]);
            },
          ),
        ),
      );
}
