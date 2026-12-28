import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:signova/core/utterance.dart';
import 'package:signova/services/cloud_log.dart';

import '../fakes.dart';

const account = CloudAccount(username: 'team30302', feed: 'signova-words', key: 'good-key');

Utterance word(String english, [int second = 0]) => Utterance(
  time: DateTime.utc(2026, 12, 29, 10, 0, second, 640),
  signs: [SignRecord(english.toUpperCase())],
  english: english,
  online: Online.waiting,
);

void main() {
  group('with a real web server', () {
    late FakeAdafruit adafruit;
    late List<Utterance> queue;
    late CloudLog cloud;

    Utterance? oldest() => queue.where((u) => u.online == Online.waiting).firstOrNull;

    CloudLog newLog() =>
        CloudLog(nextWaiting: oldest, onChanged: (_) {}, server: adafruit.url, shortestGap: Duration.zero);

    setUp(() async {
      adafruit = await FakeAdafruit.start();
      queue = [];
      cloud = newLog();
    });
    tearDown(() async {
      cloud.dispose();
      await adafruit.stop();
    });

    Future<void> until(bool Function() done) async {
      final clock = Stopwatch()..start();
      while (!done()) {
        if (clock.elapsed > const Duration(seconds: 5)) fail('still ${cloud.state} after 5 s');
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('sends the queue in order, with the time of signing', () async {
      queue = [word('Water', 1), word('Help', 2), word('Doctor', 3)];
      cloud.account = account;
      await until(() => cloud.state == CloudState.idle);
      expect(adafruit.values, ['Water', 'Help', 'Doctor']);
      expect(adafruit.rows.first['created_at'], '2026-12-29T10:00:01Z');
      expect(queue.every((u) => u.online == Online.saved), isTrue);
    });

    test('sends letters that are not English', () async {
      queue = [word('أريد ماء "الآن"')];
      cloud.account = account;
      await until(() => cloud.state == CloudState.idle);
      expect(adafruit.values, ['أريد ماء "الآن"']);
    });

    test('keeps the queue without internet and sends it later', () async {
      final port = adafruit.port;
      await adafruit.stop();
      queue = [word('Water', 1), word('Help', 2)];
      cloud.account = account;
      await until(() => cloud.state == CloudState.offline);
      expect(queue.every((u) => u.online == Online.waiting), isTrue);

      adafruit = await FakeAdafruit.start(port);
      cloud.wake();
      await until(() => cloud.state == CloudState.idle);
      expect(adafruit.values, ['Water', 'Help']);
    });

    test('does not save a word twice when the answer got lost', () async {
      adafruit.breakAfterSaving = true;
      queue = [word('Water', 1), word('Help', 2)];
      cloud.account = account;
      await until(() => cloud.state == CloudState.offline);
      expect(adafruit.values, ['Water']);
      expect(queue.first.online, Online.waiting);

      cloud.wake();
      await until(() => cloud.state == CloudState.idle);
      expect(adafruit.values, ['Water', 'Help']);
      expect(queue.every((u) => u.online == Online.saved), isTrue);
    });

    test('the same word signed twice is saved twice, also after a lost answer', () async {
      queue = [word('Water', 1)];
      cloud.account = account;
      await until(() => cloud.state == CloudState.idle);

      // This one never reaches the server.
      final port = adafruit.port;
      final before = adafruit.rows.toList();
      await adafruit.stop();
      queue.add(word('Water', 2));
      cloud.added();
      await until(() => cloud.state == CloudState.offline);

      adafruit = await FakeAdafruit.start(port);
      adafruit.rows.addAll(before);
      cloud.wake();
      await until(() => cloud.state == CloudState.idle);
      expect(adafruit.values, ['Water', 'Water']);
    });

    test('a wrong key stops the sending and keeps the queue', () async {
      queue = [word('Water')];
      cloud.account = const CloudAccount(username: 'team30302', feed: 'signova-words', key: 'bad');
      await until(() => cloud.state == CloudState.wrongKey);
      final requests = adafruit.requests;
      cloud.added(); // a new word must not knock again
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(adafruit.requests, requests);
      expect(queue.single.online, Online.waiting);

      cloud.account = account;
      await until(() => cloud.state == CloudState.idle);
      expect(adafruit.values, ['Water']);
    });

    test('a misspelled username is not mistaken for a missing feed', () async {
      const wrong = CloudAccount(username: 'team3030', feed: 'signova-words', key: 'good-key');
      expect(await cloud.check(wrong), CloudState.wrongKey);
    });

    test('says when the feed does not exist, and can make it', () async {
      adafruit.feeds.clear();
      expect(await cloud.check(account), CloudState.noFeed);
      expect(await cloud.createFeed(account), isNull);
      expect(adafruit.feeds, {'signova-words'});
      expect(await cloud.check(account), isNull);
    });

    test('a value Adafruit IO will never accept does not block the queue', () async {
      adafruit.fail = 422;
      queue = [word('Water')];
      cloud.account = account;
      await until(() => cloud.state == CloudState.idle);
      expect(queue.single.online, Online.refused);
    });

    test('a problem at Adafruit IO keeps the queue', () async {
      adafruit.fail = 503;
      queue = [word('Water')];
      cloud.account = account;
      await until(() => cloud.state == CloudState.serverProblem);
      adafruit.fail = 429;
      cloud.wake();
      await until(() => cloud.state == CloudState.tooFast);
      expect(queue.single.online, Online.waiting);
    });

    test('switching off stops it, an unfinished account counts as off', () async {
      cloud.account = const CloudAccount(username: 'x', feed: 'y', key: '');
      expect(cloud.state, CloudState.off);
      cloud.account = account;
      await until(() => cloud.state == CloudState.idle);
      cloud.account = null;
      queue = [word('Water')];
      cloud.added();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((cloud.state, adafruit.rows.length), (CloudState.off, 0));
    });
  });

  test('100 waiting words go out in under 4 minutes and never more than 30 a minute', () {
    fakeAsync((time) {
      final sentAt = <Duration>[];
      final queue = [for (var i = 0; i < 100; i++) word('Word $i', i % 60)];
      final cloud = CloudLog(
        nextWaiting: () => queue.where((u) => u.online == Online.waiting).firstOrNull,
        onChanged: (_) {},
        clock: clock.stopwatch(),
        client: MockClient((request) async {
          sentAt.add(time.elapsed);
          return http.Response(jsonEncode({}), 200);
        }),
      );
      cloud.account = account;
      time.elapse(const Duration(minutes: 4));
      expect(sentAt, hasLength(100));
      for (final start in sentAt) {
        final inOneMinute = sentAt.where((t) => t >= start && t < start + const Duration(minutes: 1));
        expect(inOneMinute.length, lessThanOrEqualTo(30));
      }
      cloud.dispose();
    });
  });

  test('tries again by itself every 5 seconds while offline', () {
    fakeAsync((time) {
      var online = false;
      var tries = 0;
      final queue = [word('Water')];
      final cloud = CloudLog(
        nextWaiting: () => queue.where((u) => u.online == Online.waiting).firstOrNull,
        onChanged: (_) {},
        clock: clock.stopwatch(),
        client: MockClient((request) async {
          if (request.method == 'GET') return http.Response('[]', 200);
          tries++;
          if (!online) throw http.ClientException('no internet');
          return http.Response('{}', 200);
        }),
      );
      cloud.account = account;
      time.elapse(const Duration(seconds: 16));
      expect(tries, inInclusiveRange(1, 4));
      expect(cloud.state, CloudState.offline);
      online = true;
      time.elapse(const Duration(seconds: 6));
      expect(cloud.state, CloudState.idle);
      expect(queue.single.online, Online.saved);
      cloud.dispose();
    });
  });

  test('gives up on an answer after 10 seconds', () {
    fakeAsync((time) {
      final queue = [word('Water')];
      final cloud = CloudLog(
        nextWaiting: () => queue.firstOrNull,
        onChanged: (_) {},
        clock: clock.stopwatch(),
        client: MockClient(
          (request) => Future.delayed(const Duration(minutes: 5), () => http.Response('{}', 200)),
        ),
      );
      cloud.account = account;
      time.elapse(const Duration(seconds: 9));
      expect(cloud.state, CloudState.sending);
      time.elapse(const Duration(seconds: 2));
      expect(cloud.state, CloudState.offline);
      cloud.dispose();
    });
  });
}
