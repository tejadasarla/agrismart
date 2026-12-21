import 'package:agrismart/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('season from the month', () {
    expect(seasonFor(DateTime(2026, 6, 1)), 'kharif');
    expect(seasonFor(DateTime(2026, 9, 30)), 'kharif');
    expect(seasonFor(DateTime(2026, 10, 1)), 'rabi');
    expect(seasonFor(DateTime(2026, 12, 21)), 'rabi');
    expect(seasonFor(DateTime(2027, 2, 28)), 'rabi');
    expect(seasonFor(DateTime(2027, 3, 1)), 'zaid');
    expect(seasonFor(DateTime(2027, 5, 31)), 'zaid');
  });
}
