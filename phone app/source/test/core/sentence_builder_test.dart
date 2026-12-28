import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:signova/core/sentence_builder.dart';
import 'package:signova/core/utterance.dart';

void main() {
  late List<List<String>> said;
  late SentenceBuilder builder;

  setUp(() {
    said = [];
    builder = SentenceBuilder(onSentence: (s) => said.add([for (final w in s) w.sign]));
  });

  void sign(String s) => builder.add(SignRecord(s));

  test('ends the sentence 2 seconds after the last sign', () {
    fakeAsync((time) {
      sign('ME');
      time.elapse(const Duration(milliseconds: 1900));
      sign('WANT');
      time.elapse(const Duration(milliseconds: 1900));
      sign('WATER');
      time.elapse(const Duration(milliseconds: 1999));
      expect(said, isEmpty);
      time.elapse(const Duration(milliseconds: 1));
      expect(said, [
        ['ME', 'WANT', 'WATER'],
      ]);
      expect(builder.signs, isEmpty);
      time.elapse(const Duration(seconds: 10));
      expect(said, hasLength(1));
    });
  });

  test('finish speaks at once, and only once', () {
    fakeAsync((time) {
      sign('YES');
      builder.finish();
      expect(said, hasLength(1));
      builder.finish();
      time.elapse(const Duration(seconds: 5));
      expect(said, hasLength(1));
    });
  });

  test('clear forgets the signs', () {
    fakeAsync((time) {
      sign('YES');
      builder.clear();
      time.elapse(const Duration(seconds: 5));
      expect(said, isEmpty);
    });
  });

  test('taking out a wrong sign gives the full pause again', () {
    fakeAsync((time) {
      sign('ME');
      sign('SEE');
      sign('WATER');
      time.elapse(const Duration(milliseconds: 1500));
      builder.removeAt(1);
      time.elapse(const Duration(milliseconds: 1500));
      expect(said, isEmpty);
      time.elapse(const Duration(milliseconds: 500));
      expect(said, [
        ['ME', 'WATER'],
      ]);
    });
  });

  test('taking out the only sign says nothing', () {
    fakeAsync((time) {
      sign('ME');
      builder.removeAt(0);
      time.elapse(const Duration(seconds: 5));
      expect(said, isEmpty);
    });
  });

  test('the pause can be changed', () {
    fakeAsync((time) {
      builder.pause = const Duration(seconds: 1);
      sign('ME');
      time.elapse(const Duration(seconds: 1));
      expect(said, hasLength(1));
    });
  });
}
