import 'package:flutter_test/flutter_test.dart';
import 'package:signova/core/battery.dart';

void main() {
  test('is low under 3.6 V, as in the old app', () {
    expect(const Battery(3.60).isLow, isFalse);
    expect(const Battery(3.59).isLow, isTrue);
  });

  test('shows nothing when the battery wire is not connected', () {
    for (final v in [0.0, 1.2, 6.6]) {
      expect(Battery(v).isMeasured, isFalse);
      expect(Battery(v).isLow, isFalse);
      expect(Battery(v).label, '--');
    }
  });

  test('bars go down with the voltage', () {
    expect([4.2, 3.9, 3.75, 3.62, 3.4].map((v) => Battery(v).bars), [4, 3, 2, 1, 0]);
    expect(const Battery(3.9).label, '3.90 V');
  });
}
