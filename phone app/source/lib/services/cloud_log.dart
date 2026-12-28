import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/utterance.dart';

/// The Adafruit IO account that receives the words.
class CloudAccount {
  const CloudAccount({required this.username, required this.feed, required this.key});

  final String username;
  final String feed;
  final String key;

  bool get isComplete => username.isNotEmpty && feed.isNotEmpty && key.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is CloudAccount && other.username == username && other.feed == feed && other.key == key;

  @override
  int get hashCode => Object.hash(username, feed, key);
}

enum CloudState {
  /// Saving online is switched off, or the account is not filled in.
  off,

  /// Everything is saved.
  idle,
  sending,

  /// No internet. The queue is kept and tried again every 5 seconds.
  offline,

  /// Adafruit IO asked us to slow down.
  tooFast,

  /// These two need the user. The app does not keep trying.
  wrongKey,
  noFeed,

  /// Adafruit IO has a problem of its own.
  serverProblem,
}

/// Sends every spoken sentence to Adafruit IO. Without internet the sentences wait in
/// a queue. A sentence leaves the queue only when Adafruit IO has confirmed it.
class CloudLog extends ChangeNotifier {
  CloudLog({
    required this.nextWaiting,
    required this.onChanged,
    http.Client? client,
    this.server = 'https://io.adafruit.com',
    this.shortestGap = const Duration(seconds: 1),
    Stopwatch? clock,
  }) : _client = client ?? http.Client(),
       _clock = (clock ?? Stopwatch())..start();

  /// The oldest sentence in the queue, or null when the queue is empty.
  final Utterance? Function() nextWaiting;

  /// Called after a sentence changed from waiting to saved or refused.
  final void Function(Utterance u) onChanged;

  final String server;
  final http.Client _client;

  /// For the waiting times. The time of day can jump when the phone corrects it.
  final Stopwatch _clock;

  /// A free account may send 30 values a minute. We stay just under that.
  static const mostPerMinute = 28;
  final Duration shortestGap;
  static const answerTimeout = Duration(seconds: 10);

  CloudAccount? _account;
  CloudState _state = CloudState.off;
  CloudState get state => _state;

  bool _working = false;
  bool _disposed = false;
  Timer? _retry;
  final _sentTimes = <Duration>[];

  /// The last sentence we sent without getting an answer.
  Utterance? _noAnswerFor;

  /// Use this account from now on. Null switches the online log off.
  set account(CloudAccount? account) {
    _account = account != null && account.isComplete ? account : null;
    if (_account == null) {
      _retry?.cancel();
      _setState(CloudState.off);
    } else {
      wake();
    }
  }

  /// Start sending if there is something in the queue.
  void wake() {
    _retry?.cancel();
    if (!_working && _account != null) _work();
  }

  /// A new sentence was added. Does not disturb a wait that is already planned, and does
  /// not knock again when Adafruit IO refused the account.
  void added() {
    final refused = _state == CloudState.wrongKey || _state == CloudState.noFeed;
    if (!refused && !(_retry?.isActive ?? false)) wake();
  }

  Future<void> _work() async {
    _working = true;
    while (!_disposed) {
      final account = _account;
      if (account == null) break;
      final next = nextWaiting();
      if (next == null) {
        _setState(CloudState.idle);
        break;
      }
      _setState(CloudState.sending);
      await _waitForTurn();
      if (_disposed || _account != account) continue;

      final result = await _send(account, next);
      if (_disposed || _account != account) continue;
      if (result == CloudState.idle) continue; // saved or refused: take the next one

      _setState(result);
      final wait = switch (result) {
        CloudState.offline => const Duration(seconds: 5),
        CloudState.serverProblem => const Duration(seconds: 10),
        CloudState.tooFast => const Duration(seconds: 30),
        _ => null, // wrongKey and noFeed: trying again cannot help
      };
      if (wait != null) _retry = Timer(wait, wake);
      break;
    }
    _working = false;
  }

  /// Sends one sentence. Returns idle when it is dealt with, otherwise what went wrong.
  Future<CloudState> _send(CloudAccount account, Utterance u) async {
    try {
      // Last time the connection broke before the answer came. It may have arrived
      // anyway, so look before sending it a second time.
      if (identical(_noAnswerFor, u) && await _isThere(account, u)) {
        _noAnswerFor = null;
        return _finish(u, Online.saved);
      }

      _noAnswerFor = u;
      _sentTimes.add(_clock.elapsed);
      final answer = await _client
          .post(
            _url(account, 'feeds/${account.feed}/data'),
            headers: _headers(account),
            body: jsonEncode({'value': u.english, 'created_at': u.time.toUtc().toIso8601String()}),
          )
          .timeout(answerTimeout);
      _noAnswerFor = null;

      final problem = _problem(answer);
      if (problem == null) return _finish(u, Online.saved);
      if (problem != CloudState.serverProblem || answer.statusCode >= 500) return problem;
      return _finish(u, Online.refused);
    } on Exception {
      return CloudState.offline;
    }
  }

  CloudState _finish(Utterance u, Online online) {
    u.online = online;
    onChanged(u);
    return CloudState.idle;
  }

  Future<bool> _isThere(CloudAccount account, Utterance u) async {
    final answer = await _client
        .get(_url(account, 'feeds/${account.feed}/data', {'limit': '30'}), headers: _headers(account))
        .timeout(answerTimeout);
    if (answer.statusCode != 200) return false;
    final rows = jsonDecode(answer.body);
    if (rows is! List) return false;
    return rows.any((row) {
      final time = row is Map ? DateTime.tryParse('${row['created_at']}') : null;
      return time != null && row['value'] == u.english && time.difference(u.time).inMilliseconds.abs() < 1000;
    });
  }

  /// Keeps us under Adafruit IO's limit, also when a long queue is sent.
  Future<void> _waitForTurn() async {
    while (!_disposed) {
      const minute = Duration(minutes: 1);
      final now = _clock.elapsed;
      _sentTimes.removeWhere((t) => now - t >= minute);
      if (_sentTimes.isEmpty) return;
      var wait = shortestGap - (now - _sentTimes.last);
      if (_sentTimes.length >= mostPerMinute) {
        final untilFree = minute - (now - _sentTimes.first);
        if (untilFree > wait) wait = untilFree;
      }
      if (wait <= Duration.zero) return;
      await Future<void>.delayed(wait);
    }
  }

  /// Checks the username, feed and key without sending a word.
  /// Returns null when everything is right.
  Future<CloudState?> check(CloudAccount account) async {
    try {
      final answer = await _client
          .get(_url(account, 'feeds/${account.feed}'), headers: _headers(account))
          .timeout(answerTimeout);
      return _problem(answer);
    } on Exception {
      return CloudState.offline;
    }
  }

  /// Makes the feed. Returns null when it worked.
  Future<CloudState?> createFeed(CloudAccount account) async {
    try {
      final answer = await _client
          .post(
            _url(account, 'feeds'),
            headers: _headers(account),
            body: jsonEncode({
              'feed': {'name': account.feed, 'key': account.feed},
            }),
          )
          .timeout(answerTimeout);
      return _problem(answer);
    } on Exception {
      return CloudState.offline;
    }
  }

  /// Null when Adafruit IO said yes, otherwise what is wrong.
  static CloudState? _problem(http.Response answer) => switch (answer.statusCode) {
    >= 200 && < 300 => null,
    401 || 403 => CloudState.wrongKey,
    // A misspelled username gives 404 too: "not found - that username does not exist".
    404 when answer.body.contains('username') => CloudState.wrongKey,
    404 => CloudState.noFeed,
    429 => CloudState.tooFast,
    _ => CloudState.serverProblem,
  };

  Uri _url(CloudAccount account, String path, [Map<String, String>? query]) =>
      Uri.parse('$server/api/v2/${Uri.encodeComponent(account.username)}/$path')
          .replace(queryParameters: query);

  Map<String, String> _headers(CloudAccount account) => {
    'X-AIO-Key': account.key,
    'Content-Type': 'application/json',
  };

  void _setState(CloudState state) {
    if (_state == state || _disposed) return;
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _client.close();
    super.dispose();
  }
}
