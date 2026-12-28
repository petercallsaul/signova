import 'dart:async';

import 'utterance.dart';

/// Collects signs until the signer pauses, then hands them over as one sentence.
class SentenceBuilder {
  SentenceBuilder({required this.onSentence, this.pause = const Duration(seconds: 2)});

  /// Called with all the signs when the pause is over.
  final void Function(List<SignRecord> signs) onSentence;

  /// How long to wait after the last sign.
  Duration pause;

  final _signs = <SignRecord>[];
  Timer? _timer;

  List<SignRecord> get signs => List.unmodifiable(_signs);

  /// Goes up each time the wait starts again, so the screen can restart its bar.
  int waitNumber = 0;

  void add(SignRecord sign) {
    _signs.add(sign);
    _startWaiting();
  }

  /// Take out a sign that was recognised wrongly.
  void removeAt(int index) {
    _signs.removeAt(index);
    _signs.isEmpty ? clear() : _startWaiting();
  }

  void clear() {
    _timer?.cancel();
    _signs.clear();
  }

  /// End the sentence without waiting for the pause.
  void finish() {
    _timer?.cancel();
    if (_signs.isEmpty) return;
    final done = List.of(_signs);
    _signs.clear();
    onSentence(done);
  }

  void _startWaiting() {
    waitNumber++;
    _timer?.cancel();
    _timer = Timer(pause, finish);
  }

  void dispose() => _timer?.cancel();
}
