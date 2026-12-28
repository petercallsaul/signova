import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

/// What the phone's voice tells us.
sealed class VoiceEvent {
  const VoiceEvent();
}

/// The voice is ready. [offline] is false if it needs the internet to speak.
class VoiceReady extends VoiceEvent {
  const VoiceReady({required this.offline});
  final bool offline;
}

/// This phone has no English voice installed.
class VoiceMissing extends VoiceEvent {
  const VoiceMissing();
}

class SpeechStarted extends VoiceEvent {
  const SpeechStarted(this.id);
  final int id;
}

class SpeechEnded extends VoiceEvent {
  const SpeechEnded(this.id, {this.worked = true});
  final int id;
  final bool worked;
}

/// The phone's voice. The real one is in android.dart, the tests use a fake.
abstract class Voice {
  Stream<VoiceEvent> get events;
  Future<void> start({required double speed});
  Future<void> say(int id, String text);
  Future<void> setSpeed(double speed);

  /// Turn these texts into sound files now, so that they start without a delay later.
  Future<void> prepare(List<String> texts);
}

enum VoiceState { starting, ready, needsInternet, missing }

/// Speaks one text after another, so a new sentence never cuts off the one before.
class Speaker extends ChangeNotifier {
  Speaker(this._voice) {
    _events = _voice.events.listen(_onEvent);
  }

  final Voice _voice;
  late final StreamSubscription<VoiceEvent> _events;
  final _queue = Queue<_Speech>();
  _Speech? _current;
  Timer? _limit;
  int _lastId = 0;

  VoiceState _state = VoiceState.starting;
  VoiceState get state => _state;

  /// The text the phone is saying right now.
  String? get speaking => _current?.text;

  Future<void> start({required double speed}) => _voice.start(speed: speed);
  Future<void> setSpeed(double speed) => _voice.setSpeed(speed);
  Future<void> prepare(List<String> texts) => _voice.prepare(texts);

  /// Say [text] when the texts before it are finished.
  /// [onStarted] gets the time in ms from now until the sound started.
  void say(String text, {void Function(int ms)? onStarted}) {
    if (text.trim().isEmpty) return;
    _queue.add(_Speech(++_lastId, text, onStarted));
    if (_current == null) _next();
  }

  void _next() {
    _limit?.cancel();
    _current = _queue.isEmpty ? null : _queue.removeFirst();
    notifyListeners();
    final speech = _current;
    if (speech == null) return;
    // If the phone never says that it finished, carry on anyway.
    _limit = Timer(Duration(milliseconds: 5000 + 200 * speech.text.length), _next);
    _voice.say(speech.id, speech.text).onError((_, _) => _onEvent(SpeechEnded(speech.id, worked: false)));
  }

  void _onEvent(VoiceEvent event) {
    switch (event) {
      case VoiceReady(:final offline):
        _state = offline ? VoiceState.ready : VoiceState.needsInternet;
        notifyListeners();
      case VoiceMissing():
        _state = VoiceState.missing;
        notifyListeners();
      case SpeechStarted(:final id):
        final speech = _current;
        if (speech == null || speech.id != id) return;
        speech.onStarted?.call(speech.clock.elapsedMilliseconds);
      case SpeechEnded(:final id):
        if (_current?.id == id) _next();
    }
  }

  @override
  void dispose() {
    _limit?.cancel();
    _events.cancel();
    super.dispose();
  }
}

class _Speech {
  _Speech(this.id, this.text, this.onStarted);
  final int id;
  final String text;
  final void Function(int ms)? onStarted;
  final clock = Stopwatch()..start();
}
