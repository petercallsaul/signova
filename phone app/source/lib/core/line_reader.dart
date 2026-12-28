/// Bluetooth delivers bytes in pieces: one piece can hold half a line or three lines.
/// This collects the pieces and gives back only complete lines.
class LineReader {
  static const _newLine = 10; // \n
  static const _carriageReturn = 13; // \r
  static const _longestLine = 200; // the glove's longest line is under 50 characters

  final _line = <int>[];
  bool _skipping = false;

  List<String> add(List<int> bytes) {
    final lines = <String>[];
    for (final byte in bytes) {
      if (byte == _newLine) {
        if (!_skipping && _line.isNotEmpty) lines.add(String.fromCharCodes(_line));
        _line.clear();
        _skipping = false;
      } else if (byte != _carriageReturn && !_skipping) {
        _line.add(byte);
        if (_line.length > _longestLine) {
          // Not one of our lines: ignore everything up to the next line end.
          _line.clear();
          _skipping = true;
        }
      }
    }
    return lines;
  }

  /// Forget a half-received line, for a new connection.
  void reset() {
    _line.clear();
    _skipping = false;
  }
}
