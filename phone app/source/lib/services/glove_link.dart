import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/glove_message.dart';
import '../core/line_reader.dart';

/// A Bluetooth device that was paired in the phone's settings.
class GloveDevice {
  const GloveDevice({required this.name, required this.address, this.isSerial = false});

  final String name;
  final String address;

  /// The device offers the serial port service, as the HC-05 does.
  final bool isSerial;

  /// HC-05 and its relatives go to the top of the list.
  bool get looksLikeGlove => RegExp('signova|hc-?0[56]|linvor|jdy|spp', caseSensitive: false).hasMatch(name);
}

enum BluetoothState { ready, off, noPermission, missing }

/// What the phone's Bluetooth tells us while a connection is used.
sealed class PortEvent {
  const PortEvent();
}

class PortOpened extends PortEvent {
  const PortOpened();
}

class PortData extends PortEvent {
  const PortData(this.bytes);
  final List<int> bytes;
}

/// Could not connect, or the connection was lost.
class PortClosed extends PortEvent {
  const PortClosed();
}

/// The phone's Bluetooth. The real one is in android.dart, the tests use a fake.
abstract class BluetoothPort {
  Stream<PortEvent> get events;
  Future<BluetoothState> state();

  /// Android 12 and newer ask the user before an app may use Bluetooth. After two refusals
  /// Android stops asking. Then this opens the app's page in the phone's settings.
  Future<bool> askPermission();
  Future<bool> askTurnOn();

  /// The phone's Bluetooth settings, where a new glove is paired.
  Future<void> openSettings();

  Future<List<GloveDevice>> pairedDevices();
  Future<void> open(String address);
  Future<void> close();
}

enum LinkState { disconnected, connecting, connected, retrying }

/// Something is wrong although Bluetooth itself is connected.
enum LinkTrouble {
  /// Nothing came for a long time. The glove sends its battery every 10 seconds.
  silent,

  /// Bytes arrive, but they are not our lines: usually a wrong baud rate.
  unreadable,
}

/// Keeps the connection to the glove alive and hands over its lines.
class GloveLink extends ChangeNotifier {
  GloveLink(this._port, {required this.onLine}) {
    _events = _port.events.listen(_onEvent);
  }

  final BluetoothPort _port;

  /// Called for every complete line from the glove.
  final void Function(String line) onLine;

  static const silentAfter = Duration(seconds: 25);

  final _reader = LineReader();
  late final StreamSubscription<PortEvent> _events;
  Timer? _retry;
  Timer? _silence;

  /// The glove we want to be connected to. Null after the user disconnects.
  GloveDevice? _wanted;
  GloveDevice? get glove => _wanted;

  LinkState _state = LinkState.disconnected;
  LinkState get state => _state;
  bool get isConnected => _state == LinkState.connected;

  LinkTrouble? _trouble;
  LinkTrouble? get trouble => _trouble;

  /// How many times in a row connecting has failed.
  int failures = 0;

  int _strangeBytes = 0;

  Future<void> connect(GloveDevice glove) async {
    _retry?.cancel();
    _wanted = glove;
    failures = 0;
    await _open(LinkState.connecting);
  }

  Future<void> disconnect() async {
    _retry?.cancel();
    _wanted = null;
    _set(LinkState.disconnected);
    await _port.close();
  }

  /// Do not wait for the next try, for example when Bluetooth was just switched on.
  void tryNow() {
    if (_state != LinkState.retrying) return;
    _retry?.cancel();
    _open(LinkState.retrying);
  }

  Future<void> _open(LinkState state) async {
    _set(state);
    try {
      await _port.open(_wanted!.address);
    } on Object {
      _lost();
    }
  }

  void _onEvent(PortEvent event) {
    if (_wanted == null) return;
    switch (event) {
      case PortOpened():
        failures = 0;
        _strangeBytes = 0;
        _reader.reset();
        _set(LinkState.connected);
        _heard();
      case PortData(:final bytes):
        if (_state != LinkState.connected) return;
        _strangeBytes += bytes.length;
        for (final line in _reader.add(bytes)) {
          if (GloveMessage.parse(line) != null) {
            _strangeBytes = 0;
            _heard();
          }
          onLine(line);
        }
        if (_strangeBytes > 150) _setTrouble(LinkTrouble.unreadable);
      case PortClosed():
        _lost();
    }
  }

  /// The connection failed or broke: try again, first quickly, then every 5 seconds.
  void _lost() {
    if (_wanted == null) return;
    failures++;
    _set(LinkState.retrying);
    _retry?.cancel();
    _retry = Timer(Duration(seconds: failures.clamp(1, 5)), () => _open(LinkState.retrying));
  }

  void _heard() {
    _setTrouble(null);
    _silence?.cancel();
    _silence = Timer(silentAfter, () => _setTrouble(LinkTrouble.silent));
  }

  void _set(LinkState state) {
    if (state != LinkState.connected) {
      _silence?.cancel();
      _trouble = null;
    }
    _state = state;
    notifyListeners();
  }

  void _setTrouble(LinkTrouble? trouble) {
    if (_trouble == trouble) return;
    _trouble = trouble;
    notifyListeners();
  }

  @override
  void dispose() {
    _retry?.cancel();
    _silence?.cancel();
    _events.cancel();
    super.dispose();
  }
}
