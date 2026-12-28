/// Turns signs into English. ASL has its own word order, so
/// "ME WANT WATER" has to become "I want some water."
class SentenceBook {
  SentenceBook(Map<String, String> sentences) : sentences = Map.of(sentences);

  /// Key: signs with one space between them. Value: the English sentence.
  final Map<String, String> sentences;

  static const defaultSentences = {
    'HELLO FRIEND': 'Hello, my friend!',
    'YES PLEASE': 'Yes, please.',
    'NO THANK-YOU': 'No, thank you.',
    'SORRY ME LATE': 'Sorry, I am late.',
    'ME WANT WATER': 'I want some water.',
    'ME WANT EAT': 'I want to eat.',
    'BATHROOM WHERE': 'Where is the bathroom?',
    'WANT WHAT': 'What do you want?',
    'PLEASE HELP ME': 'Please help me.',
    'ME SICK CALL DOCTOR': 'I feel sick. Call a doctor.',
    'DOCTOR WHERE': 'Where is the doctor?',
    'ME WANT SEE DOCTOR': 'I want to see a doctor.',
    'AGAIN PLEASE': 'Can you say that again, please?',
    'PLEASE WRITE': 'Please write it down.',
    'YES ME UNDERSTAND': 'Yes, I understand.',
    'WAIT PLEASE': 'Please wait.',
    'PLEASE STOP': 'Please stop.',
    'ME EAT FINISH': 'I have finished eating.',
    'NOW ME GO SCHOOL': 'I am going to school now.',
    'BYE I-LOVE-YOU': 'Bye, I love you!',
  };

  /// All 31 signs of the project, the 20 recorded ones first.
  static const knownSigns = [
    'HELLO', 'FRIEND', 'YES', 'NO', 'PLEASE', 'THANK-YOU', 'SORRY', 'ME', //
    'WANT', 'WATER', 'EAT', 'HELP', 'SICK', 'CALL', 'DOCTOR', 'SEE', //
    'BATHROOM', 'WHERE', 'FINISH', 'I-LOVE-YOU', //
    'WHAT', 'LATE', 'AGAIN', 'WRITE', 'UNDERSTAND', 'WAIT', 'STOP', //
    'NOW', 'GO', 'SCHOOL', 'BYE',
  ];

  static const _questions = {'WHERE', 'WHAT'};
  static const _actions = {'HELP', 'CALL', 'SEE', 'WANT', 'WRITE', 'WAIT', 'STOP', 'UNDERSTAND'};

  /// English for one sign on its own: THANK-YOU becomes "Thank you".
  static String word(String sign) => _capital(_lower(sign));

  /// English for everything that was signed before the pause.
  String toEnglish(List<String> signs) {
    if (signs.isEmpty) return '';
    final single = _withoutRepeats(signs);
    if (single.length == 1) return _find(signs) ?? word(single.single);
    return _bestSplit(signs).map((piece) => _find(piece) ?? _wordByWord(piece)).join(' ');
  }

  /// The sentence for exactly these signs, or null if there is none.
  String? _find(List<String> signs) =>
      sentences[signs.join(' ')] ?? sentences[_withoutRepeats(signs).join(' ')];

  /// The glove can send a sign twice if the hand moved a little while holding it.
  static List<String> _withoutRepeats(List<String> signs) => [
    for (var i = 0; i < signs.length; i++)
      if (i == 0 || signs[i] != signs[i - 1]) signs[i],
  ];

  /// People do not always pause between sentences: HELLO FRIEND ME WANT WATER
  /// gives [HELLO FRIEND] and [ME WANT WATER]. Of all the ways to cut the row,
  /// this takes the one that leaves the fewest signs outside a known sentence.
  List<List<String>> _bestSplit(List<String> signs) {
    // best[n] is the best way to cut the first n signs.
    final best = <_Split>[const _Split([], 0)];
    for (var end = 1; end <= signs.length; end++) {
      // Leave the last sign over as a single word...
      var choice = best[end - 1].plusWord(signs[end - 1]);
      // ...or end with a sentence we know, if that leaves fewer signs over.
      for (var start = 0; start < end; start++) {
        final piece = signs.sublist(start, end);
        if (_find(piece) == null) continue;
        final split = best[start].plusSentence(piece);
        if (split.isBetterThan(choice)) choice = split;
      }
      best.add(choice);
    }
    return best.last.pieces;
  }

  /// For signs that are not one of the sentences: say the words one after another.
  static String _wordByWord(List<String> row) {
    final signs = _withoutRepeats(row);
    final words = [
      for (var i = 0; i < signs.length; i++)
        // The sign ME is "me" after an action (help me), and "I" everywhere else.
        if (signs[i] == 'ME' && (i == 0 || !_actions.contains(signs[i - 1]))) 'I' else _lower(signs[i]),
    ];
    return _capital(words.join(' ')) + (signs.any(_questions.contains) ? '?' : '.');
  }

  static String _lower(String sign) =>
      sign == 'I-LOVE-YOU' ? 'I love you' : sign.toLowerCase().replaceAll('-', ' ');

  static String _capital(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// One way to cut a row of signs into pieces.
class _Split {
  const _Split(this.pieces, this.leftOver, {this.endsWithWords = false});

  final List<List<String>> pieces;
  final int leftOver; // signs that belong to no known sentence
  final bool endsWithWords;

  _Split plusSentence(List<String> piece) => _Split([...pieces, piece], leftOver);

  _Split plusWord(String sign) {
    final row = endsWithWords
        ? [
            ...pieces.sublist(0, pieces.length - 1),
            [...pieces.last, sign],
          ]
        : [
            ...pieces,
            [sign],
          ];
    return _Split(row, leftOver + 1, endsWithWords: true);
  }

  bool isBetterThan(_Split other) =>
      leftOver < other.leftOver || (leftOver == other.leftOver && pieces.length < other.pieces.length);
}
