import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:signova/core/line_reader.dart';

void main() {
  test('joins pieces and splits lines', () {
    final r = LineReader();
    expect(r.add('WORD:WA'.codeUnits), isEmpty);
    expect(r.add('TER:100:0.2\nBAT:3.9'.codeUnits), ['WORD:WATER:100:0.2']);
    expect(r.add('2\r\nREADY\n\n'.codeUnits), ['BAT:3.92', 'READY']);
  });

  test('gives the same lines however the bytes are cut', () {
    final sent = [for (var i = 0; i < 200; i++) i % 7 == 0 ? 'BAT:3.${i % 90 + 10}' : 'WORD:SIGN$i:100:0.2'];
    final bytes = sent.map((l) => '$l\n').join().codeUnits;
    final random = Random(1);
    for (var round = 0; round < 50; round++) {
      final r = LineReader();
      final got = <String>[];
      for (var at = 0; at < bytes.length;) {
        final end = min(bytes.length, at + 1 + random.nextInt(60));
        got.addAll(r.add(bytes.sublist(at, end)));
        at = end;
      }
      expect(got, sent);
    }
  });

  test('drops an endless line, then carries on', () {
    final r = LineReader();
    expect(r.add(List.filled(5000, 65)), isEmpty);
    expect(r.add('tail\nWORD:YES:100:0.2\n'.codeUnits), ['WORD:YES:100:0.2']);
  });

  test('reset forgets half a line', () {
    final r = LineReader()..add('WORD:WA'.codeUnits);
    r.reset();
    expect(r.add('READY\n'.codeUnits), ['READY']);
  });
}
