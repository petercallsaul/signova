/// Where a spoken sentence is on its way to Adafruit IO.
enum Online {
  /// Not meant for the online log: practice, or saving online was off.
  no,

  /// In the queue: waiting for the internet or for its turn.
  waiting,

  /// Adafruit IO confirmed it.
  saved,

  /// Adafruit IO will never accept it, so it is not tried again.
  refused,
}

/// One sign as the phone received it, with the glove's numbers.
class SignRecord {
  SignRecord(this.sign, {this.confidence, this.decisionMs, this.shownMs});

  final String sign;
  final int? confidence; // how sure the glove was, 0 to 100
  final double? decisionMs; // how long the model took on the STM32

  /// From the word reaching the phone until it is on the screen. Known one moment later.
  int? shownMs;

  Map<String, Object?> toJson() => {
    'sign': sign,
    if (confidence != null) 'confidence': confidence,
    if (decisionMs != null) 'decisionMs': decisionMs,
    if (shownMs != null) 'shownMs': shownMs,
  };

  factory SignRecord.fromJson(Map<String, Object?> json) => SignRecord(
    json['sign'] as String,
    confidence: (json['confidence'] as num?)?.toInt(),
    decisionMs: (json['decisionMs'] as num?)?.toDouble(),
    shownMs: (json['shownMs'] as num?)?.toInt(),
  );
}

/// One thing the phone said: a sentence, or one word in word-by-word mode.
class Utterance {
  Utterance({
    required this.time,
    required this.signs,
    required this.english,
    this.practice = false,
    this.online = Online.no,
    this.speechMs,
  });

  final DateTime time;
  final List<SignRecord> signs;
  final String english;

  /// Made with the buttons on the screen, not with the glove.
  final bool practice;

  Online online;

  /// From the decision to speak until the sound started.
  int? speechMs;

  String get signText => signs.map((s) => s.sign).join(' ');

  Map<String, Object?> toJson() => {
    'time': time.toUtc().toIso8601String(),
    'signs': [for (final s in signs) s.toJson()],
    'english': english,
    if (practice) 'practice': true,
    'online': online.name,
    if (speechMs != null) 'speechMs': speechMs,
  };

  factory Utterance.fromJson(Map<String, Object?> json) => Utterance(
    time: DateTime.parse(json['time'] as String).toLocal(),
    signs: [for (final s in json['signs'] as List) SignRecord.fromJson((s as Map).cast())],
    english: json['english'] as String,
    practice: json['practice'] == true,
    online: Online.values.asNameMap()[json['online']] ?? Online.no,
    speechMs: (json['speechMs'] as num?)?.toInt(),
  );

  /// The history as a table for Excel or Google Sheets.
  static String toCsv(Iterable<Utterance> all) {
    final rows = [
      'time,signs,english,confidence_%,decision_ms,word_shown_ms,speech_started_ms,source,saved_online',
      for (final u in all)
        [
          u.time.toIso8601String().substring(0, 19).replaceFirst('T', ' '),
          u.signText,
          u.english,
          u.signs.map((s) => s.confidence ?? '').join(' '),
          u.signs.map((s) => s.decisionMs ?? '').join(' '),
          u.signs.map((s) => s.shownMs ?? '').join(' '),
          u.speechMs ?? '',
          u.practice ? 'practice' : 'glove',
          u.online.name,
        ].map((cell) => _csvCell('$cell'.trim())).join(','),
    ];
    return '${rows.join('\r\n')}\r\n';
  }

  static String _csvCell(String text) =>
      text.contains(RegExp('[",\r\n]')) ? '"${text.replaceAll('"', '""')}"' : text;
}
