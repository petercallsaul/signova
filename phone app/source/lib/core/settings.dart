/// Everything the user can choose. Saved on the phone as settings.json.
class Settings {
  /// false: wait for a pause and speak a whole sentence.
  /// true: speak each word as soon as it arrives.
  bool wordByWord = false;

  /// How long the signer must pause before the sentence is spoken.
  double pauseSeconds = 2;

  /// 1 is the phone's normal speaking speed.
  double voiceSpeed = 1;

  bool vibrate = true;
  bool keepScreenOn = true;

  bool saveOnline = false;
  String aioUsername = '';
  String aioFeed = 'signova-words';
  String aioKey = '';

  /// The last glove, so the app can connect by itself next time.
  String? gloveAddress;
  String? gloveName;

  /// The test page counts everything after this moment.
  DateTime? testStart;

  Settings();

  Map<String, Object?> toJson() => {
    'wordByWord': wordByWord,
    'pauseSeconds': pauseSeconds,
    'voiceSpeed': voiceSpeed,
    'vibrate': vibrate,
    'keepScreenOn': keepScreenOn,
    'saveOnline': saveOnline,
    'aioUsername': aioUsername,
    'aioFeed': aioFeed,
    'aioKey': aioKey,
    'gloveAddress': gloveAddress,
    'gloveName': gloveName,
    'testStart': testStart?.toUtc().toIso8601String(),
  };

  /// Missing or damaged values fall back to the defaults above.
  factory Settings.fromJson(Map<String, Object?> json) {
    final s = Settings();
    T read<T>(String name, T otherwise) => json[name] is T ? json[name] as T : otherwise;
    double number(String name, double otherwise, double low, double high) =>
        json[name] is num ? (json[name] as num).toDouble().clamp(low, high) : otherwise;
    s.wordByWord = read('wordByWord', s.wordByWord);
    s.pauseSeconds = number('pauseSeconds', s.pauseSeconds, 1, 4);
    s.voiceSpeed = number('voiceSpeed', s.voiceSpeed, 0.5, 1.5);
    s.vibrate = read('vibrate', s.vibrate);
    s.keepScreenOn = read('keepScreenOn', s.keepScreenOn);
    s.saveOnline = read('saveOnline', s.saveOnline);
    s.aioUsername = read('aioUsername', s.aioUsername);
    s.aioFeed = read('aioFeed', s.aioFeed);
    s.aioKey = read('aioKey', s.aioKey);
    s.gloveAddress = read('gloveAddress', null);
    s.gloveName = read('gloveName', null);
    s.testStart = DateTime.tryParse(read('testStart', null) ?? '')?.toLocal();
    return s;
  }
}
