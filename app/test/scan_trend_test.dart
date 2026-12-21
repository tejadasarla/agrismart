import 'package:agrismart/models.dart';
import 'package:flutter_test/flutter_test.dart';

LeafScan check(String label, {String? severity}) => LeafScan(
      crop: 'tomato',
      label: label,
      confidence: 0.9,
      status: 'ok',
      severity: severity,
    );

void main() {
  // Lists are newest first, like the history screen.
  test('one check has nothing to compare with', () {
    expect(scanTrend([check('Tomato: Early blight')]), ScanTrend.first);
  });

  test('disease gone is better', () {
    expect(
      scanTrend([check('Tomato: Healthy'), check('Tomato: Early blight', severity: 'mild')]),
      ScanTrend.better,
    );
  });

  test('disease after a healthy check is a new problem', () {
    expect(scanTrend([check('Early blight'), check('Tomato: Healthy')]), ScanTrend.newProblem);
  });

  test('same disease, lower severity is better; higher is worse', () {
    final mild = check('Tomato: Early blight', severity: 'mild');
    final severe = check('Early Blight', severity: 'severe');
    expect(scanTrend([mild, severe]), ScanTrend.better);
    expect(scanTrend([severe, mild]), ScanTrend.worse);
  });

  test('same disease without a severity is no change', () {
    expect(scanTrend([check('Rice: Blast'), check('Rice: Blast')]), ScanTrend.same);
  });

  test('another disease is a change', () {
    expect(
      scanTrend([check('Tomato: Late blight'), check('Tomato: Early blight')]),
      ScanTrend.changed,
    );
  });

  test('unclear photos are skipped', () {
    expect(
      scanTrend([check('Unclear'), check('Tomato: Healthy'), check('Tomato: Leaf mold')]),
      ScanTrend.better,
    );
    expect(scanTrend([check('Unclear'), check('Tomato: Healthy')]), ScanTrend.first);
  });
}
