import 'dart:async';
import 'dart:collection';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'core/alerts.dart';
import 'core/battery.dart';
import 'core/glove_message.dart';
import 'core/sentence_book.dart';
import 'core/sentence_builder.dart';
import 'core/settings.dart';
import 'core/test_numbers.dart';
import 'core/utterance.dart';
import 'services/cloud_log.dart';
import 'services/glove_link.dart';
import 'services/phone.dart';
import 'services/speaker.dart';
import 'services/store.dart';

/// Connects all the parts:
/// glove -> word -> sentence -> speech, history and Adafruit IO.
/// The screens read their data from here and call the methods below.
class AppModel extends ChangeNotifier with WidgetsBindingObserver {
  AppModel({
    required this.bluetooth,
    required Voice voice,
    required this.phone,
    required this.store,
    http.Client? client,
    String server = 'https://io.adafruit.com',
    Duration cloudGap = const Duration(seconds: 1),
  }) {
    glove = GloveLink(bluetooth, onLine: _onLine)..addListener(_onGloveChanged);
    speaker = Speaker(voice)..addListener(notifyListeners);
    cloud = CloudLog(
      nextWaiting: _oldestWaiting,
      onChanged: (_) => _historyChanged(),
      client: client,
      server: server,
      shortestGap: cloudGap,
    )..addListener(notifyListeners);
    builder = SentenceBuilder(onSentence: _say);
  }

  final BluetoothPort bluetooth;
  final Phone phone;
  final Store store;
  late final GloveLink glove;
  late final Speaker speaker;
  late final CloudLog cloud;
  late final SentenceBuilder builder;

  Settings settings = Settings();
  SentenceBook book = SentenceBook(SentenceBook.defaultSentences);

  /// Everything the phone has said, newest first.
  final history = <Utterance>[];
  static const _longestHistory = 1000;

  /// The last lines from the glove, for the "Glove messages" page. Newest first.
  final gloveLines = ListQueue<(DateTime, String)>();
  static const _mostLines = 300;

  Battery? battery;
  bool soundOff = false;

  /// If connecting fails, this tells whether the reason is on the phone's side.
  BluetoothState _bluetoothState = BluetoothState.ready;

  /// Signs come from buttons on the screen instead of the glove.
  bool practice = false;

  /// What is on the big panel.
  Utterance? current;

  List<Alert> get alerts => activeAlerts(
    bluetooth: glove.state == LinkState.retrying ? _bluetoothState : BluetoothState.ready,
    battery: glove.isConnected ? battery : null,
    trouble: glove.trouble,
    soundOff: soundOff,
    voice: speaker.state,
    cloud: cloud.state,
  );

  TestNumbers get numbers => TestNumbers(history, since: settings.testStart);

  // ---- start and stop ----

  Future<void> load() async {
    final savedSettings = await store.read('settings');
    if (savedSettings is Map) settings = Settings.fromJson(savedSettings.cast());
    if (settings.aioKey.isNotEmpty) settings.aioKey = await phone.unlock(settings.aioKey);

    final savedSentences = await store.read('sentences');
    if (savedSentences is Map) book = SentenceBook(savedSentences.cast());

    final savedHistory = await store.read('history');
    if (savedHistory is List) {
      for (final row in savedHistory) {
        try {
          history.add(Utterance.fromJson((row as Map).cast()));
        } on Object {
          continue; // one damaged row must not lose the others
        }
      }
    }

    builder.pause = _pause;
    notifyListeners();

    WidgetsBinding.instance.addObserver(this);
    unawaited(phone.keepScreenOn(settings.keepScreenOn));
    unawaited(checkSound());
    unawaited(speaker.start(speed: settings.voiceSpeed).then((_) => _prepareSpeech()));
    _useAccount();

    // Connect to the last glove without asking.
    final address = settings.gloveAddress;
    if (address != null) {
      unawaited(glove.connect(GloveDevice(name: settings.gloveName ?? 'Glove', address: address)));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    checkSound();
    glove.tryNow();
    cloud.wake();
    // The user may have just installed an English voice.
    if (speaker.state != VoiceState.ready) speaker.start(speed: settings.voiceSpeed);
  }

  Future<void> checkSound() async {
    final off = await phone.soundIsOff();
    if (off == soundOff) return;
    soundOff = off;
    notifyListeners();
  }

  // ---- from the glove ----

  void _onLine(String line) {
    gloveLines.addFirst((DateTime.now(), line));
    if (gloveLines.length > _mostLines) gloveLines.removeLast();

    switch (GloveMessage.parse(line)) {
      case WordMessage(:final sign, :final confidence, :final decisionMs):
        _addSign(SignRecord(sign, confidence: confidence, decisionMs: decisionMs));
      case BatteryMessage(:final volts):
        battery = Battery(volts);
        notifyListeners();
      case ReadyMessage() || null:
        notifyListeners(); // only shown on the "Glove messages" page
    }
  }

  void _onGloveChanged() {
    if (!glove.isConnected) battery = null;
    if (glove.state == LinkState.retrying) _checkBluetooth();
    notifyListeners();
  }

  Future<void> _checkBluetooth() async {
    final state = await bluetooth.state();
    if (state == _bluetoothState) return;
    _bluetoothState = state;
    notifyListeners();
  }

  /// For the button on the "Bluetooth is off" and "not allowed" warnings.
  Future<void> fixBluetooth() async {
    await (_bluetoothState == BluetoothState.off ? bluetooth.askTurnOn() : bluetooth.askPermission());
    glove.tryNow();
  }

  void _addSign(SignRecord sign) {
    _measureShown(sign);
    if (settings.vibrate) phone.vibrate(times: 1);
    if (settings.wordByWord) {
      _say([sign]);
    } else {
      builder.add(sign);
      notifyListeners();
    }
  }

  /// Measures the time until the word has been drawn on the screen.
  void _measureShown(SignRecord sign) {
    final binding = SchedulerBinding.instance;
    if (binding.lifecycleState case final state? when state != AppLifecycleState.resumed) return;
    final clock = Stopwatch()..start();
    binding.addPostFrameCallback((_) => sign.shownMs = clock.elapsedMilliseconds);
  }

  // ---- speaking ----

  /// Speaks the signs, and puts them in the history and in the queue for Adafruit IO.
  void _say(List<SignRecord> signs) {
    final english = settings.wordByWord && signs.length == 1
        ? SentenceBook.word(signs.single.sign)
        : book.toEnglish([for (final s in signs) s.sign]);
    final said = Utterance(
      time: DateTime.now(),
      signs: signs,
      english: english,
      practice: practice,
      online: !practice && _account != null ? Online.waiting : Online.no,
    );
    current = said;
    history.insert(0, said);
    _shortenHistory();
    speaker.say(
      english,
      onStarted: (ms) {
        said.speechMs = ms;
        _historyChanged();
      },
    );
    checkSound();
    _historyChanged();
    if (said.online == Online.waiting) cloud.added();
  }

  /// End the sentence now instead of waiting for the pause.
  void speakNow() => builder.finish();

  void clearSigns() {
    builder.clear();
    notifyListeners();
  }

  void removeSign(int index) {
    builder.removeAt(index);
    notifyListeners();
  }

  void sayAgain(Utterance u) {
    speaker.say(u.english);
    checkSound();
  }

  void setWordByWord(bool on) {
    speakNow(); // do not lose signs that were already made
    change((s) => s.wordByWord = on);
  }

  // ---- connection and practice ----

  Future<void> connect(GloveDevice device) async {
    stopPractice();
    change((s) {
      s.gloveAddress = device.address;
      s.gloveName = device.name;
    });
    await glove.connect(device);
  }

  Future<void> disconnect() async {
    // Forget the glove, so the app does not connect again at the next start.
    change((s) => s.gloveAddress = null);
    await glove.disconnect();
  }

  void startPractice() {
    if (glove.state != LinkState.disconnected) disconnect();
    builder.clear();
    current = null; // a sentence from the glove must not look like practice
    practice = true;
    notifyListeners();
  }

  void stopPractice() {
    if (!practice) return;
    builder.clear();
    practice = false;
    if (current?.practice ?? false) current = null;
    notifyListeners();
  }

  void practiceSign(String sign) {
    if (practice) _addSign(SignRecord(sign));
  }

  // ---- history ----

  Utterance? _oldestWaiting() {
    for (final u in history.reversed) {
      if (u.online == Online.waiting) return u;
    }
    return null;
  }

  /// Keeps the history from growing forever. Never drops what is not saved online yet.
  void _shortenHistory() {
    for (var i = history.length - 1; i > 0 && history.length > _longestHistory; i--) {
      if (history[i].online != Online.waiting) history.removeAt(i);
    }
  }

  void _historyChanged() {
    store.write('history', [for (final u in history) u.toJson()]);
    notifyListeners();
  }

  /// Returns a function that puts it back.
  VoidCallback deleteFromHistory(Utterance u) {
    final index = history.indexOf(u);
    if (index < 0) return () {};
    history.removeAt(index);
    if (identical(current, u)) current = null;
    _historyChanged();
    return () {
      history.insert(index.clamp(0, history.length), u);
      _historyChanged();
      if (u.online == Online.waiting) cloud.added();
    };
  }

  VoidCallback clearHistory() {
    final all = List.of(history);
    history.clear();
    current = null;
    _historyChanged();
    return () {
      history.addAll(all);
      _historyChanged();
      cloud.added();
    };
  }

  Future<bool> saveHistoryFile() {
    final day = DateTime.now().toIso8601String().substring(0, 10);
    return phone.saveFile('signova-$day.csv', Utterance.toCsv(history));
  }

  // ---- sentences ----

  /// Adds a sentence, or changes the one that had the signs [oldSigns].
  void saveSentence(List<String> signs, String english, {String? oldSigns}) {
    final entries = book.sentences.entries.toList();
    final index = entries.indexWhere((e) => e.key == oldSigns);
    final entry = MapEntry(signs.join(' '), english.trim());
    index < 0 ? entries.add(entry) : entries[index] = entry;
    _useSentences(Map.fromEntries(entries));
  }

  /// Returns a function that puts it back.
  VoidCallback deleteSentence(String signs) {
    final before = Map.of(book.sentences);
    _useSentences(Map.of(before)..remove(signs));
    return () => _useSentences(before);
  }

  VoidCallback restoreDefaultSentences() {
    final before = Map.of(book.sentences);
    _useSentences(SentenceBook.defaultSentences);
    return () => _useSentences(before);
  }

  void _useSentences(Map<String, String> sentences) {
    book = SentenceBook(sentences);
    store.write('sentences', book.sentences);
    _prepareSpeech();
    notifyListeners();
  }

  /// Makes the sound files for everything the glove can say, so speech starts at once.
  void _prepareSpeech() =>
      speaker.prepare([...book.sentences.values, ...SentenceBook.knownSigns.map(SentenceBook.word)]);

  // ---- settings ----

  /// Changes one or more settings, uses them, and saves them.
  void change(void Function(Settings s) edit) {
    final speed = settings.voiceSpeed;
    edit(settings);
    builder.pause = _pause;
    phone.keepScreenOn(settings.keepScreenOn);
    if (settings.voiceSpeed != speed) speaker.setSpeed(settings.voiceSpeed).then((_) => _prepareSpeech());
    _useAccount();
    _saveSettings();
    notifyListeners();
  }

  /// The key for Adafruit IO is only written to the phone in encrypted form.
  Future<void> _saveSettings() async {
    final locked = settings.aioKey.isEmpty ? '' : await phone.lock(settings.aioKey);
    // Read the settings after waiting, so the newest ones are always saved last.
    await store.write('settings', settings.toJson()..['aioKey'] = locked);
  }

  Duration get _pause => Duration(milliseconds: (settings.pauseSeconds * 1000).round());

  CloudAccount? _account;

  void _useAccount() {
    final account = CloudAccount(
      username: settings.aioUsername,
      feed: settings.aioFeed,
      key: settings.aioKey,
    );
    final wanted = settings.saveOnline && account.isComplete ? account : null;
    if (wanted == _account) return;
    _account = wanted;
    cloud.account = wanted;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    builder.dispose();
    glove.dispose();
    speaker.dispose();
    cloud.dispose();
    super.dispose();
  }
}
