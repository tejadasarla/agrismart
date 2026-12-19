import 'dart:math' as math;

import '../i18n.dart';
import 'api.dart';

/// Translates the app's screen text into a language that is not written by hand,
/// in small batches, and keeps it on the phone. Only missing keys are sent, so
/// screens added later are translated the next time the language is picked.
class Translator {
  static const _batchSize = 45;
  static const _parallel = 3;

  static Future<void> ensure(String code, {void Function(double done)? onProgress}) async {
    final missing = L.missingKeys(code);
    if (missing.isEmpty) return;
    final english = L.english;
    final batches = [
      for (var i = 0; i < missing.length; i += _batchSize)
        missing.sublist(i, math.min(i + _batchSize, missing.length)),
    ];

    var done = 0;
    for (var i = 0; i < batches.length; i += _parallel) {
      final group = batches.sublist(i, math.min(i + _parallel, batches.length));
      final results = await Future.wait([
        for (final keys in group) Api.translate(code, {for (final k in keys) k: english[k]!}),
      ]);
      for (var j = 0; j < group.length; j++) {
        // A text Gemini got wrong (lost a {placeholder}) stays in English.
        await L.saveTranslated(code, {
          for (final k in group[j]) k: results[j][k] ?? english[k]!,
        });
        done += group[j].length;
      }
      onProgress?.call(done / missing.length);
    }
  }
}
