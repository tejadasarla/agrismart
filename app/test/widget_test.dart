// Replaces the default counter test that flutter create adds.
import 'package:agrismart/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cap() capitalises crop names for display', () {
    expect(cap('rice'), 'Rice');
    expect(cap(null), '—');
  });
}
