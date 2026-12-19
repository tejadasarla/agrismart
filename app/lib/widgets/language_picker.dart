import 'package:flutter/material.dart';

import '../i18n.dart';
import '../services/api.dart';
import '../services/translator.dart';
import '../theme.dart';
import 'common.dart';

/// Switches the app language. A language that is not written by hand is translated
/// first (one time), with a progress dialog. Returns false if that failed.
Future<bool> switchLanguage(BuildContext context, String code) async {
  if (L.missingKeys(code).isNotEmpty) {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TranslateDialog(code: code),
    );
    if (ok != true) {
      if (context.mounted) showSnack(context, L.t('translateFailed'));
      return false;
    }
  }
  await L.setLang(code);
  try {
    await Api.saveLanguage(code);
  } catch (_) {
    // Kept on the phone anyway.
  }
  return true;
}

class _TranslateDialog extends StatefulWidget {
  final String code;
  const _TranslateDialog({required this.code});

  @override
  State<_TranslateDialog> createState() => _TranslateDialogState();
}

class _TranslateDialogState extends State<_TranslateDialog> {
  double _done = 0;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      await Translator.ensure(widget.code, onProgress: (d) {
        if (mounted) setState(() => _done = d);
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final language = L.language(widget.code);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(L.f('translating', {'lang': language.name})),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          LinearProgressIndicator(value: _done == 0 ? null : _done, minHeight: 6),
          const SizedBox(height: 12),
          Text(L.t('translateNote'), style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
        ]),
      ),
    );
  }
}

/// Every language, two to a row, for the Me sheet and the first intro page.
class LanguageGrid extends StatelessWidget {
  final String selected;
  final List<AppLanguage> languages;
  final VoidCallback? onChanged; // e.g. close the sheet
  const LanguageGrid({super.key, required this.selected, required this.languages, this.onChanged});

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      padding: EdgeInsets.zero,
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 2.6,
      children: [
        for (final l in languages)
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: l.code == selected ? AppColors.turmeric : AppColors.line,
                width: l.code == selected ? 3 : 1.5,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () async {
                if (await switchLanguage(context, l.code)) onChanged?.call();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF0EA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(l.letter, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        l.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                      ),
                      Text(l.english, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    ]),
                  ),
                  if (l.code == selected) const Icon(Icons.check_circle, size: 20, color: AppColors.ink),
                ]),
              ),
            ),
          ),
      ],
    );
  }
}
