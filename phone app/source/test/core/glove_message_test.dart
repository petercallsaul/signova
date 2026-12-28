import 'package:flutter_test/flutter_test.dart';
import 'package:signova/core/glove_message.dart';

void main() {
  test('reads a word from the newest firmware', () {
    final m = GloveMessage.parse('WORD:I-LOVE-YOU:97:0.900') as WordMessage;
    expect((m.sign, m.confidence, m.decisionMs), ('I-LOVE-YOU', 97, 0.9));
  });

  test('reads a word from the 3-NN firmware', () {
    final m = GloveMessage.parse('WORD:WATER:100:0.214') as WordMessage;
    expect(m.sign, 'WATER');
    expect(m.confidence, 100);
    expect(m.decisionMs, closeTo(0.214, 1e-9));
  });

  test('reads a word from the older Edge Impulse firmware', () {
    final m = GloveMessage.parse('WORD:THANK-YOU:93:41') as WordMessage;
    expect((m.sign, m.confidence, m.decisionMs), ('THANK-YOU', 93, 41.0));
  });

  test('reads a word without numbers, and a word whose numbers are damaged', () {
    expect((GloveMessage.parse('WORD:HELLO') as WordMessage).confidence, isNull);
    final m = GloveMessage.parse('WORD:HELLO:x:NaN') as WordMessage;
    expect((m.sign, m.confidence, m.decisionMs), ('HELLO', null, null));
  });

  test('keeps the confidence between 0 and 100', () {
    expect((GloveMessage.parse('WORD:YES:250:1') as WordMessage).confidence, 100);
    expect((GloveMessage.parse('WORD:YES:-5:1') as WordMessage).confidence, 0);
  });

  test('reads the battery', () {
    expect((GloveMessage.parse('BAT:3.92') as BatteryMessage).volts, 3.92);
    expect((GloveMessage.parse('BAT:3.92\r') as BatteryMessage).volts, 3.92);
  });

  test('reads READY', () => expect(GloveMessage.parse('READY'), isA<ReadyMessage>()));

  test('ignores half lines and lines meant for the computer', () {
    for (final line in [
      '', ' ', ':', 'WORD', 'WORD:', 'WORD::100:1', 'ORD:WATER:100:0.2', 'TER:100:0.214', //
      'BAT:', 'BAT:abc', 'BAT:3.9:2', 'BAT:99', 'BAT:-1', 'READY:1', 'word:WATER', //
      'CAL,flat,3000',
      'ERR,MPU-6050 not responding',
      'KNN,WATER,3/3',
      'NN,WATER,97',
      'MODEL,20',
      'WORD:W\u00ffTER:100:1',
    ]) {
      expect(GloveMessage.parse(line), isNull, reason: '"$line"');
    }
  });

  test('cleans sign names typed by a person', () {
    expect(GloveMessage.cleanSign(' thank you '), 'THANK-YOU');
    expect(GloveMessage.cleanSign('i_love_you'), 'I-LOVE-YOU');
    expect(GloveMessage.cleanSign('!!'), isNull);
  });
}
