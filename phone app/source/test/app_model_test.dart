import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:signova/app_model.dart';
import 'package:signova/core/utterance.dart';
import 'package:signova/services/glove_link.dart';
import 'package:signova/services/store.dart';

import 'fakes.dart';

/// The whole path without the screens: bytes from the glove, sentence, speech, history,
/// files on disk and a small Adafruit IO server on this computer.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // allow real HTTP to our own server

  const hc05 = GloveDevice(name: 'HC-05', address: '98:D3:31:00:00:01', isSerial: true);
  late Directory folder;
  late FakeAdafruit adafruit;
  late FakeBluetooth bluetooth;
  late FakeVoice voice;
  late FakePhone phone;
  late AppModel app;

  Future<AppModel> startApp() async {
    bluetooth = FakeBluetooth();
    voice = FakeVoice();
    phone = FakePhone();
    app = AppModel(
      bluetooth: bluetooth,
      voice: voice,
      phone: phone,
      store: Store(folder),
      server: adafruit.url,
      cloudGap: Duration.zero,
    );
    await app.load();
    return app;
  }

  /// Waits until [done] is true, at most 5 seconds.
  Future<void> until(bool Function() done) async {
    final clock = Stopwatch()..start();
    while (!done()) {
      if (clock.elapsed > const Duration(seconds: 5)) fail('waited too long');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  void useAdafruit() => app.change((s) {
    s.saveOnline = true;
    s.aioUsername = 'team30302';
    s.aioKey = 'good-key';
  });

  Object? savedFile(String name) => jsonDecode(File('${folder.path}/$name.json').readAsStringSync());

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('signova_model');
    adafruit = await FakeAdafruit.start();
    await startApp();
  });

  tearDown(() async {
    app.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50)); // the last file is being written
    await adafruit.stop();
    await folder.delete(recursive: true);
  });

  test('signs become one sentence that is shown, spoken and saved online', () async {
    useAdafruit();
    await app.connect(hc05);
    await until(() => app.glove.isConnected);
    app.builder.pause = const Duration(milliseconds: 60); // so the test does not take 2 seconds

    bluetooth.send('WORD:ME:100:0.214\nWORD:WANT:66:0.2');
    bluetooth.send('14\nWORD:WATER:100:0.214\n');
    expect(app.builder.signs.map((s) => s.sign), ['ME', 'WANT', 'WATER']);
    expect(voice.said, isEmpty);

    await until(() => adafruit.rows.isNotEmpty && app.current!.online == Online.saved);
    expect(voice.said, ['I want some water.']);
    expect(app.current!.english, 'I want some water.');
    expect(app.current!.signs[1].confidence, 66);
    expect(adafruit.values, ['I want some water.']);
    expect(phone.buzzes, 3);
    expect(app.builder.signs, isEmpty);
  });

  test('word by word speaks and saves every word at once', () async {
    useAdafruit();
    app.setWordByWord(true);
    await app.connect(hc05);
    await until(() => app.glove.isConnected);
    bluetooth.send('WORD:HELLO:100:0.2\nWORD:FRIEND:100:0.2\nWORD:THANK-YOU:100:0.2\n');
    expect(voice.said.first, 'Hello');
    await until(() => adafruit.rows.length == 3);
    await until(() => voice.said.length == 3);
    expect(voice.said, ['Hello', 'Friend', 'Thank you']);
    expect(adafruit.values, ['Hello', 'Friend', 'Thank you']);
  });

  test('changing to word by word does not lose the signs that were already made', () async {
    await app.connect(hc05);
    await until(() => app.glove.isConnected);
    bluetooth.send('WORD:HELLO:100:0.2\nWORD:FRIEND:100:0.2\n');
    app.setWordByWord(true);
    expect(app.history.single.english, 'Hello, my friend!');
  });

  test('without internet the words wait on the phone, survive a restart, and are sent once', () async {
    useAdafruit();
    app.setWordByWord(true);
    await app.connect(hc05);
    await until(() => app.glove.isConnected);
    final port = adafruit.port;
    await adafruit.stop();
    bluetooth.send('WORD:HELLO:100:0.2\nWORD:WATER:100:0.2\n');
    await until(() => (app.numbers.waiting) == 2);

    // The app is closed by Android before the internet is back.
    await until(() => File('${folder.path}/history.json').existsSync());
    await until(() => (savedFile('history')! as List).length == 2);
    app.dispose();
    adafruit = await FakeAdafruit.start(port);
    await startApp();

    await until(() => app.numbers.saved == 2);
    expect(adafruit.values, ['Hello', 'Water']); // the oldest first
    expect(app.settings.wordByWord, isTrue);
  });

  test('practice is never saved online and never counted', () async {
    useAdafruit();
    app.setWordByWord(true);
    app.startPractice();
    app.practiceSign('HELLO');
    expect(voice.said, ['Hello']);
    expect(app.history.single.practice, isTrue);
    expect(app.history.single.online, Online.no);
    expect(app.numbers.words, 0);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(adafruit.rows, isEmpty);

    app.stopPractice();
    app.practiceSign('HELLO'); // the buttons do nothing outside practice
    expect(app.history, hasLength(1));
    expect(app.current, isNull);
  });

  test('connecting to the glove ends practice', () async {
    app.startPractice();
    await app.connect(hc05);
    expect(app.practice, isFalse);
  });

  test('connects to the last glove by itself after a restart, but not after "Disconnect"', () async {
    await app.connect(hc05);
    await until(() => app.glove.isConnected);
    await until(() => File('${folder.path}/settings.json').existsSync());
    await until(() => (savedFile('settings')! as Map)['gloveAddress'] == hc05.address);
    app.dispose();
    await startApp();
    await until(() => app.glove.isConnected);
    expect(bluetooth.opened, [hc05.address]);
    expect(app.glove.glove!.name, 'HC-05');

    await app.disconnect();
    await until(() => (savedFile('settings')! as Map)['gloveAddress'] == null);
    app.dispose();
    await startApp();
    expect(app.glove.state, LinkState.disconnected);
  });

  test('the key for Adafruit IO is only on disk in encrypted form', () async {
    useAdafruit();
    await until(() => File('${folder.path}/settings.json').existsSync());
    await until(() => (savedFile('settings')! as Map)['aioKey'] != '');
    expect(File('${folder.path}/settings.json').readAsStringSync(), isNot(contains('good-key')));
    app.dispose();
    await startApp();
    expect(app.settings.aioKey, 'good-key');
  });

  test('quick changes are saved in the right order', () async {
    useAdafruit();
    for (var i = 0; i < 20; i++) {
      app.change((s) => s.pauseSeconds = 1 + i / 10);
    }
    await until(() => File('${folder.path}/settings.json').existsSync());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect((savedFile('settings')! as Map)['pauseSeconds'], closeTo(2.9, 0.001));
  });

  test('low battery and silent volume give a warning', () async {
    await app.connect(hc05);
    await until(() => app.glove.isConnected);
    bluetooth.send('BAT:3.92\n');
    expect(app.alerts, isEmpty);
    phone.silent = true;
    bluetooth.send('BAT:3.55\n');
    await app.checkSound();
    expect(app.alerts.map((a) => a.kind.name), ['batteryLow', 'soundOff']);
    bluetooth.breakConnection();
    expect(app.battery, isNull); // an old value would be wrong now
  });

  test('says when the phone\'s Bluetooth is off, and connects after switching it on', () async {
    await app.connect(hc05);
    await until(() => app.glove.isConnected);
    bluetooth
      ..gloveIsOn = false
      ..now = BluetoothState.off
      ..breakConnection();
    await until(() => app.alerts.isNotEmpty);
    expect(app.alerts.single.kind.name, 'bluetoothOff');
    bluetooth.gloveIsOn = true;
    await app.fixBluetooth();
    await until(() => app.glove.isConnected);
    expect(app.alerts, isEmpty);
  });

  test('delete and clear can be undone', () async {
    app.startPractice();
    app.setWordByWord(true);
    for (final sign in ['HELLO', 'WATER', 'EAT']) {
      app.practiceSign(sign);
    }
    final undoDelete = app.deleteFromHistory(app.history[1]);
    expect(app.history.map((u) => u.english), ['Eat', 'Hello']);
    undoDelete();
    expect(app.history.map((u) => u.english), ['Eat', 'Water', 'Hello']);
    final undoClear = app.clearHistory();
    expect(app.history, isEmpty);
    undoClear();
    expect(app.history.map((u) => u.english), ['Eat', 'Water', 'Hello']);
  });

  test('own sentences are used at once and kept after a restart', () async {
    app.saveSentence(['ME', 'WANT', 'BATHROOM'], ' I need the bathroom. ');
    app.saveSentence(['ME', 'WANT', 'WATER'], 'Water, please.', oldSigns: 'ME WANT WATER');
    expect(app.book.toEnglish(['ME', 'WANT', 'BATHROOM']), 'I need the bathroom.');
    expect(app.book.sentences, hasLength(21));
    expect(voice.prepared, contains('I need the bathroom.'));
    await until(() => File('${folder.path}/sentences.json').existsSync());
    app.dispose();
    await startApp();
    expect(app.book.toEnglish(['ME', 'WANT', 'WATER']), 'Water, please.');
    final undo = app.restoreDefaultSentences();
    expect(app.book.sentences, hasLength(20));
    undo();
    expect(app.book.sentences, hasLength(21));
  });

  test('every sentence and word gets a sound file in advance', () async {
    await until(() => voice.prepared.isNotEmpty);
    expect(voice.prepared, contains('I feel sick. Call a doctor.'));
    expect(voice.prepared, contains('Thank you'));
    expect(voice.prepared.toSet(), hasLength(voice.prepared.length));
  });

  test('damaged files do not stop the app', () async {
    app.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    File('${folder.path}/settings.json').writeAsStringSync('{"pauseSeconds": "x", "gloveAddress": 5');
    File('${folder.path}/sentences.json').writeAsStringSync('[1, 2]');
    File('${folder.path}/history.json').writeAsStringSync(
      '[{"time": "never"}, 7, {"time":"2026-12-27T10:00:00Z","signs":[{"sign":"HELLO"}],"english":"Hello"}]',
    );
    await startApp();
    expect(app.settings.pauseSeconds, 2);
    expect(app.book.sentences, hasLength(20));
    expect(app.history.single.english, 'Hello');
  });

  test('the glove can send anything without breaking the app', () async {
    await app.connect(hc05);
    await until(() => app.glove.isConnected);
    bluetooth
      ..sendBytes([0, 255, 254, 10, 13, 10])
      ..send('WORD:\nWORD::\nBAT:abc\nBAT:\nREADY\nWORD:WATER\n:::\nWORD:NaN:NaN:NaN\n');
    expect(app.builder.signs.map((s) => s.sign), ['WATER', 'NAN']);
    expect(app.battery, isNull);
  });

  test('coming back to the app looks for the glove at once', () async {
    await app.connect(hc05);
    await until(() => app.glove.isConnected);
    bluetooth.gloveIsOn = false;
    bluetooth.breakConnection();
    expect(app.glove.state, LinkState.retrying);
    bluetooth.gloveIsOn = true;
    app.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await until(() => app.glove.isConnected);
    expect(bluetooth.opened, hasLength(2));
  });
}
