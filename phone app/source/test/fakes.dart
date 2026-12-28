import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:signova/services/glove_link.dart';
import 'package:signova/services/phone.dart';
import 'package:signova/services/speaker.dart';

/// Stands in for the phone's Bluetooth and the glove behind it.
class FakeBluetooth implements BluetoothPort {
  final _events = StreamController<PortEvent>.broadcast(sync: true);
  BluetoothState now = BluetoothState.ready;
  bool gloveIsOn = true;
  bool permissionAnswer = true;
  bool openThrows = false;
  List<GloveDevice> paired = const [
    GloveDevice(name: 'JBL Flip', address: '11:22:33:44:55:66'),
    GloveDevice(name: 'HC-05', address: '98:D3:31:00:00:01', isSerial: true),
  ];
  final opened = <String>[];
  int closed = 0;
  int settingsOpened = 0;

  @override
  Stream<PortEvent> get events => _events.stream;

  @override
  Future<BluetoothState> state() async => now;

  @override
  Future<bool> askPermission() async {
    if (permissionAnswer) now = BluetoothState.ready;
    return permissionAnswer;
  }

  @override
  Future<bool> askTurnOn() async {
    now = BluetoothState.ready;
    return true;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<List<GloveDevice>> pairedDevices() async => paired;

  @override
  Future<void> open(String address) async {
    if (openThrows) throw StateError('no bluetooth');
    opened.add(address);
    scheduleMicrotask(() => _events.add(gloveIsOn ? const PortOpened() : const PortClosed()));
  }

  @override
  Future<void> close() async => closed++;

  void send(String text) => _events.add(PortData(utf8.encode(text)));
  void sendBytes(List<int> bytes) => _events.add(PortData(bytes));
  void breakConnection() => _events.add(const PortClosed());
}

/// Stands in for the phone's voice. By default it "speaks" instantly.
class FakeVoice implements Voice {
  final _events = StreamController<VoiceEvent>.broadcast(sync: true);
  final said = <String>[];
  List<String> prepared = [];
  final speeds = <double>[];
  bool finishesByItself = true;
  bool sayThrows = false;
  bool offline = true;

  @override
  Stream<VoiceEvent> get events => _events.stream;

  @override
  Future<void> start({required double speed}) async {
    speeds.add(speed);
    emit(VoiceReady(offline: offline));
  }

  @override
  Future<void> say(int id, String text) async {
    if (sayThrows) throw StateError('voice broke');
    said.add(text);
    if (!finishesByItself) return;
    scheduleMicrotask(() {
      emit(SpeechStarted(id));
      emit(SpeechEnded(id));
    });
  }

  @override
  Future<void> setSpeed(double speed) async => speeds.add(speed);

  @override
  Future<void> prepare(List<String> texts) async => prepared = texts;

  void emit(VoiceEvent event) => _events.add(event);
}

class FakePhone implements Phone {
  bool screenStaysOn = false;
  bool silent = false;
  int buzzes = 0;
  int voiceSettingsOpened = 0;
  final files = <String, String>{};

  @override
  Future<void> keepScreenOn(bool on) async => screenStaysOn = on;

  @override
  Future<void> vibrate({required int times}) async => buzzes += times;

  @override
  Future<bool> soundIsOff() async => silent;

  @override
  Future<bool> saveFile(String name, String text) async {
    files[name] = text;
    return true;
  }

  @override
  Future<void> openVoiceSettings() async => voiceSettingsOpened++;

  @override
  Future<String> lock(String secret) async => 'locked:${secret.split('').reversed.join()}';

  @override
  Future<String> unlock(String locked) async =>
      locked.startsWith('locked:') ? locked.substring(7).split('').reversed.join() : '';
}

/// A small web server that behaves like Adafruit IO. Real HTTP, on this computer only.
class FakeAdafruit {
  FakeAdafruit._(this._server) {
    _server.listen(_answer);
  }

  static Future<FakeAdafruit> start([int port = 0]) async =>
      FakeAdafruit._(await HttpServer.bind(InternetAddress.loopbackIPv4, port));

  final HttpServer _server;
  final rows = <Map<String, Object?>>[];
  final feeds = {'signova-words'};
  String key = 'good-key';
  int requests = 0;

  /// Answer with this code instead of saving.
  int? fail;

  /// Save the value, then break the connection before answering.
  bool breakAfterSaving = false;

  int get port => _server.port;
  String get url => 'http://127.0.0.1:$port';
  List<Object?> get values => [for (final row in rows) row['value']];
  Future<void> stop() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    requests++;
    final body = await utf8.decodeStream(request);
    final path = request.uri.pathSegments; // api v2 user feeds [feed] [data]
    final response = request.response;
    Future<void> send(int code, [Object? json]) async {
      response.statusCode = code;
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(json ?? {'error': 'code $code'}));
      await response.close();
    }

    if (fail != null) return send(fail!);
    // These answers are copied from the real io.adafruit.com.
    if (path[2] != 'team30302') return send(404, {'error': 'not found - that username does not exist'});
    if (request.headers.value('X-AIO-Key') != key) {
      return send(401, {'error': 'request failed - invalid API key provided'});
    }
    if (path.length == 4 && request.method == 'POST') {
      feeds.add(((jsonDecode(body) as Map)['feed'] as Map)['name'] as String);
      return send(201, {});
    }
    if (!feeds.contains(path[4])) return send(404);
    if (path.length == 5) return send(200, {'key': path[4]});
    if (request.method == 'GET') return send(200, rows.reversed.take(30).toList());

    final sent = (jsonDecode(body) as Map).cast<String, Object?>();
    // Adafruit IO gives the time back in whole seconds.
    final time = DateTime.parse(sent['created_at'] as String).toUtc();
    rows.add({'value': sent['value'], 'created_at': '${time.toIso8601String().substring(0, 19)}Z'});
    if (breakAfterSaving) {
      breakAfterSaving = false;
      (await response.detachSocket(writeHeaders: false)).destroy();
      return;
    }
    return send(200, rows.last);
  }
}
