import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:signova/core/sentence_book.dart';

String say(String signs) => SentenceBook(SentenceBook.defaultSentences).toEnglish(signs.split(' '));

void main() {
  test('has exactly the sentences of sentences.csv', () {
    final rows = File('test/core/sentences.csv').readAsLinesSync().skip(1).where((l) => l.trim().isNotEmpty);
    final csv = {
      for (final row in rows)
        row.substring(0, row.indexOf(',')): row.substring(row.indexOf(',') + 1).replaceAll('"', ''),
    };
    expect(csv, hasLength(20));
    expect(SentenceBook.defaultSentences, csv);
  });

  test('every sentence uses known signs only', () {
    final signs = SentenceBook.defaultSentences.keys.expand((k) => k.split(' ')).toSet();
    expect(signs.difference(SentenceBook.knownSigns.toSet()), isEmpty);
    expect(SentenceBook.knownSigns.toSet(), hasLength(31));
  });

  test('says each known sentence', () {
    SentenceBook.defaultSentences.forEach((signs, english) => expect(say(signs), english));
  });

  test('two sentences without a pause between them', () {
    expect(say('HELLO FRIEND ME WANT WATER'), 'Hello, my friend! I want some water.');
    expect(say('ME SICK CALL DOCTOR DOCTOR WHERE'), 'I feel sick. Call a doctor. Where is the doctor?');
  });

  test('leaves as few signs over as possible', () {
    expect(say('YES PLEASE HELP ME'), 'Yes. Please help me.');
    expect(say('ME WANT WATER PLEASE'), 'I want some water. Please.');
  });

  test('ignores a sign that came twice in a row', () {
    expect(say('ME ME WANT WATER WATER'), 'I want some water.');
    expect(say('ME WANT WANT DOCTOR'), 'I want doctor.');
    expect(say('WATER WATER WATER'), 'Water');
  });

  test('words that are no known sentence', () {
    expect(say('ME WANT DOCTOR'), 'I want doctor.');
    expect(say('DOCTOR HELP ME'), 'Doctor help me.');
    expect(say('NO ME SEE FRIEND'), 'No I see friend.');
    expect(say('WATER WHERE'), 'Water where?');
    expect(say('HELLO I-LOVE-YOU'), 'Hello I love you.');
    expect(say('WATER'), 'Water');
    expect(say('ME'), 'Me');
    expect(say('NEW-SIGN'), 'New sign');
  });

  test('sentences the user adds, also with one sign or a repeated sign', () {
    final book = SentenceBook(const {'WATER': 'Water, please.', 'NO NO': 'Stop that!'});
    expect(book.toEnglish(['WATER']), 'Water, please.');
    expect(book.toEnglish(['NO', 'NO']), 'Stop that!');
    expect(book.toEnglish(['NO']), 'No');
  });

  test('one sign on its own', () {
    expect(SentenceBook.word('THANK-YOU'), 'Thank you');
    expect(SentenceBook.word('I-LOVE-YOU'), 'I love you');
    expect(SentenceBook.word('WATER'), 'Water');
  });

  test('nothing signed, nothing said', () {
    expect(SentenceBook(const {}).toEnglish([]), '');
  });

  test('a long row of signs is quick to translate', () {
    final signs = [for (var i = 0; i < 200; i++) SentenceBook.knownSigns[(i * 7) % 31]];
    final clock = Stopwatch()..start();
    expect(SentenceBook(SentenceBook.defaultSentences).toEnglish(signs), isNotEmpty);
    expect(clock.elapsedMilliseconds, lessThan(500));
  });
}
