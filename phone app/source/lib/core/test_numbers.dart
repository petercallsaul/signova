import 'dart:math';

import 'utterance.dart';

/// The numbers for the response time and cloud log tests, worked out from the history.
/// Practice signs never count.
class TestNumbers {
  TestNumbers(Iterable<Utterance> history, {DateTime? since})
    : _counted = [
        for (final u in history)
          if (!u.practice && (since == null || !u.time.isBefore(since))) u,
      ];

  final List<Utterance> _counted;

  Iterable<SignRecord> get _signs => _counted.expand((u) => u.signs);

  /// Signs that came from the glove and were spoken.
  int get words => _signs.length;

  /// Phone part only: from the word reaching the phone until it is on the screen.
  Times get shown => Times([for (final s in _signs) ?s.shownMs]);

  /// Phone part only: from the decision to speak until the sound started.
  Times get speech => Times([for (final u in _counted) ?u.speechMs]);

  int get toSave => _counted.where((u) => u.online != Online.no).length;
  int get saved => _counted.where((u) => u.online == Online.saved).length;
  int get waiting => _counted.where((u) => u.online == Online.waiting).length;
}

class Times {
  const Times(this.ms);
  final List<int> ms;

  bool get isEmpty => ms.isEmpty;
  double get mean => ms.reduce((a, b) => a + b) / ms.length;
  int get longest => ms.reduce(max);
}
