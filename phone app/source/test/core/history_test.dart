import 'package:flutter_test/flutter_test.dart';
import 'package:signova/core/settings.dart';
import 'package:signova/core/test_numbers.dart';
import 'package:signova/core/utterance.dart';

Utterance said(
  String signs, {
  DateTime? time,
  bool practice = false,
  Online online = Online.no,
  int? speechMs,
  int? shownMs,
}) => Utterance(
  time: time ?? DateTime(2026, 12, 29, 10, 5, 7),
  signs: [
    for (final s in signs.split(' ')) SignRecord(s, confidence: 100, decisionMs: 0.214, shownMs: shownMs),
  ],
  english: 'He said "$signs", ok',
  practice: practice,
  online: online,
  speechMs: speechMs,
);

void main() {
  test('an utterance is the same after saving and loading', () {
    final before = said('ME WANT', online: Online.waiting, speechMs: 120, shownMs: 17);
    final after = Utterance.fromJson(before.toJson());
    expect(after.toJson(), before.toJson());
    expect(after.time, before.time);
    expect(after.online, Online.waiting);
    expect(after.signs.last.sign, 'WANT');
  });

  test('the table can be opened in Excel, also with commas and quotes', () {
    final table = Utterance.toCsv([
      said('ME WANT', speechMs: 120, shownMs: 17, online: Online.saved),
      said('HELLO', practice: true),
    ]);
    expect(table.split('\r\n'), [
      'time,signs,english,confidence_%,decision_ms,word_shown_ms,speech_started_ms,source,saved_online',
      '2026-12-29 10:05:07,ME WANT,"He said ""ME WANT"", ok",100 100,0.214 0.214,17 17,120,glove,saved',
      '2026-12-29 10:05:07,HELLO,"He said ""HELLO"", ok",100,0.214,,,practice,no',
      '',
    ]);
  });

  test('the test numbers count only the glove, and only after the start of the test', () {
    final start = DateTime(2026, 12, 29, 10);
    final numbers = TestNumbers([
      said('ME WANT WATER', shownMs: 10, speechMs: 100, online: Online.saved),
      said('HELLO', shownMs: 30, speechMs: 300, online: Online.waiting),
      said('YES', shownMs: 9999, speechMs: 9999, practice: true),
      said('NO', shownMs: 9999, speechMs: 9999, time: DateTime(2026, 12, 29, 9, 59), online: Online.saved),
    ], since: start);
    expect(numbers.words, 4);
    expect(numbers.shown.mean, 15);
    expect(numbers.shown.longest, 30);
    expect(numbers.speech.mean, 200);
    expect((numbers.toSave, numbers.saved, numbers.waiting), (2, 1, 1));
    expect(TestNumbers(const []).speech.isEmpty, isTrue);
  });

  test('settings are the same after saving, and wrong values are ignored', () {
    final s = Settings()
      ..pauseSeconds = 3
      ..wordByWord = true
      ..gloveAddress = 'A'
      ..testStart = DateTime(2026, 12, 28);
    expect(Settings.fromJson(s.toJson()).toJson(), s.toJson());
    final odd = Settings.fromJson({
      'pauseSeconds': 900,
      'voiceSpeed': 'fast',
      'vibrate': 1,
      'gloveAddress': 5,
      'testStart': 'soon',
    });
    expect(odd.pauseSeconds, 4);
    expect(odd.voiceSpeed, 1);
    expect(odd.vibrate, isTrue);
    expect(odd.gloveAddress, isNull);
    expect(odd.testStart, isNull);
  });
}
