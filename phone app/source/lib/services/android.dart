import 'dart:io';

import 'package:flutter/services.dart';

import 'glove_link.dart';
import 'phone.dart';
import 'speaker.dart';

/// The Dart side of the three Kotlin files in android/app/src/main/kotlin:
/// GloveBluetooth.kt, SpeechVoice.kt and PhoneTools.kt.

/// Talks to GloveBluetooth.kt.
class AndroidBluetooth implements BluetoothPort {
  static const _calls = MethodChannel('signova/bluetooth');
  static const _news = EventChannel('signova/bluetooth/events');

  @override
  late final Stream<PortEvent> events = _news.receiveBroadcastStream().map(
    (event) => switch (event) {
      'opened' => const PortOpened(),
      final Uint8List bytes => PortData(bytes),
      _ => const PortClosed(),
    },
  );

  @override
  Future<BluetoothState> state() async =>
      BluetoothState.values.asNameMap()[await _calls.invokeMethod<String>('state')] ?? BluetoothState.missing;

  @override
  Future<bool> askPermission() async => await _calls.invokeMethod<bool>('askPermission') ?? false;

  @override
  Future<bool> askTurnOn() async => await _calls.invokeMethod<bool>('askTurnOn') ?? false;

  @override
  Future<void> openSettings() => _calls.invokeMethod('openSettings');

  @override
  Future<List<GloveDevice>> pairedDevices() async {
    final rows = await _calls.invokeListMethod<Map<Object?, Object?>>('pairedDevices') ?? const [];
    return [
      for (final row in rows)
        GloveDevice(
          name: row['name'] as String,
          address: row['address'] as String,
          isSerial: row['serial'] == true,
        ),
    ];
  }

  @override
  Future<void> open(String address) => _calls.invokeMethod('open', address);

  @override
  Future<void> close() => _calls.invokeMethod('close');
}

/// Talks to SpeechVoice.kt.
class AndroidVoice implements Voice {
  static const _calls = MethodChannel('signova/voice');
  static const _news = EventChannel('signova/voice/events');

  @override
  late final Stream<VoiceEvent> events = _news.receiveBroadcastStream().map((event) {
    final news = (event as Map).cast<String, Object?>();
    return switch (news['type']) {
      'ready' => VoiceReady(offline: news['offline'] == true),
      'started' => SpeechStarted(news['id'] as int),
      'ended' => SpeechEnded(news['id'] as int, worked: news['worked'] == true),
      _ => const VoiceMissing(),
    };
  });

  @override
  Future<void> start({required double speed}) => _calls.invokeMethod('start', speed);

  @override
  Future<void> say(int id, String text) => _calls.invokeMethod('say', {'id': id, 'text': text});

  @override
  Future<void> setSpeed(double speed) => _calls.invokeMethod('setSpeed', speed);

  @override
  Future<void> prepare(List<String> texts) => _calls.invokeMethod('prepare', texts);
}

/// Talks to PhoneTools.kt.
class AndroidPhone implements Phone {
  static const _calls = MethodChannel('signova/phone');

  /// The app's private folder. Other apps cannot read it.
  Future<Directory> appFolder() async => Directory((await _calls.invokeMethod<String>('appFolder'))!);

  @override
  Future<void> keepScreenOn(bool on) => _calls.invokeMethod('keepScreenOn', on);

  @override
  Future<void> vibrate({required int times}) => _calls.invokeMethod('vibrate', times);

  @override
  Future<bool> soundIsOff() async => await _calls.invokeMethod<bool>('soundIsOff') ?? false;

  @override
  Future<bool> saveFile(String name, String text) async =>
      await _calls.invokeMethod<bool>('saveFile', {'name': name, 'text': text}) ?? false;

  @override
  Future<void> openVoiceSettings() => _calls.invokeMethod('openVoiceSettings');

  @override
  Future<String> lock(String secret) async => await _calls.invokeMethod<String>('lock', secret) ?? '';

  @override
  Future<String> unlock(String locked) async => await _calls.invokeMethod<String>('unlock', locked) ?? '';
}
