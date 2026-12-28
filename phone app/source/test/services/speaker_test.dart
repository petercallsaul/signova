import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:signova/services/speaker.dart';

import '../fakes.dart';

void main() {
  late FakeVoice voice;
  late Speaker speaker;

  void timed(void Function(FakeAsync time) body) => fakeAsync((time) {
    voice = FakeVoice()..finishesByItself = false;
    speaker = Speaker(voice);
    body(time);
    speaker.dispose();
  });

  test('a new sentence waits until the one before is finished', () {
    timed((time) {
      speaker.say('One');
      speaker.say('Two');
      time.flushMicrotasks();
      expect(voice.said, ['One']);
      expect(speaker.speaking, 'One');
      voice.emit(const SpeechEnded(1));
      expect(voice.said, ['One', 'Two']);
      voice.emit(const SpeechEnded(2));
      expect(speaker.speaking, isNull);
    });
  });

  test('tells how long it took until the sound started', () {
    timed((time) {
      int? started;
      speaker.say('One', onStarted: (ms) => started = ms);
      expect(started, isNull);
      voice.emit(const SpeechStarted(1));
      expect(started, isNotNull);
    });
  });

  test('carries on when the phone never says that it finished', () {
    timed((time) {
      speaker.say('One');
      speaker.say('Two');
      time.elapse(const Duration(seconds: 10));
      expect(voice.said, ['One', 'Two']);
      voice.emit(const SpeechEnded(1)); // too late, must not skip "Two"
      expect(speaker.speaking, 'Two');
    });
  });

  test('carries on when the voice breaks', () {
    timed((time) {
      voice.sayThrows = true;
      speaker.say('One');
      time.flushMicrotasks();
      expect(speaker.speaking, isNull);
      voice.sayThrows = false;
      speaker.say('Two');
      expect(voice.said, ['Two']);
    });
  });

  test('says nothing for an empty text', () {
    timed((time) {
      speaker.say('  ');
      expect(voice.said, isEmpty);
    });
  });

  test('knows if the voice works without internet', () {
    timed((time) {
      expect(speaker.state, VoiceState.starting);
      voice.emit(const VoiceReady(offline: true));
      expect(speaker.state, VoiceState.ready);
      voice.emit(const VoiceReady(offline: false));
      expect(speaker.state, VoiceState.needsInternet);
      voice.emit(const VoiceMissing());
      expect(speaker.state, VoiceState.missing);
    });
  });
}
