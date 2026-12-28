/// The lines the glove sends over Bluetooth, turned into Dart objects.
///
///   WORD:WATER:97:0.900    sign, confidence in %, decision time in ms
///   BAT:3.92               battery voltage, about every 10 s
///   READY                  sent once when the glove has started
sealed class GloveMessage {
  const GloveMessage();

  /// Reads one line. Returns null when the line is not a complete message,
  /// for example the second half of a line when we connect in the middle of it.
  static GloveMessage? parse(String line) {
    final parts = line.trim().split(':');
    switch (parts.first) {
      case 'WORD' when parts.length >= 2:
        final sign = cleanSign(parts[1]);
        if (sign == null) return null;
        final confidence = parts.length > 2 ? int.tryParse(parts[2]) : null;
        final time = parts.length > 3 ? double.tryParse(parts[3]) : null;
        return WordMessage(
          sign,
          confidence: confidence?.clamp(0, 100),
          decisionMs: time != null && time >= 0 && time.isFinite ? time : null,
        );
      case 'BAT' when parts.length == 2:
        final volts = double.tryParse(parts[1]);
        if (volts == null || volts < 0 || volts > 10) return null;
        return BatteryMessage(volts);
      case 'READY' when parts.length == 1:
        return const ReadyMessage();
      default:
        return null;
    }
  }

  /// Sign names are written like THANK-YOU: capital letters, no spaces.
  /// Returns null if the text cannot be a sign name.
  static String? cleanSign(String text) {
    final sign = text.trim().toUpperCase().replaceAll(RegExp(r'[\s_]+'), '-');
    return RegExp(r"^[A-Z0-9][A-Z0-9'-]*$").hasMatch(sign) ? sign : null;
  }
}

/// The glove recognised a sign.
class WordMessage extends GloveMessage {
  const WordMessage(this.sign, {this.confidence, this.decisionMs});

  final String sign;

  /// How sure the glove's model was, 0 to 100. The glove does not send unsure signs.
  final int? confidence;

  /// How long the model took on the STM32, in milliseconds.
  final double? decisionMs;
}

/// The glove measured its battery.
class BatteryMessage extends GloveMessage {
  const BatteryMessage(this.volts);
  final double volts;
}

/// The glove has just started.
class ReadyMessage extends GloveMessage {
  const ReadyMessage();
}
