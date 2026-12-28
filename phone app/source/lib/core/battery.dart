/// Rules for the glove's battery: one LiPo cell, 4.2 V full, about 3.3 V empty.
class Battery {
  const Battery(this.volts);

  final double volts;

  /// Below this the app shows the battery in red and warns the user.
  static const lowVolts = 3.6;

  /// A LiPo cell is always between these. Anything else means the battery
  /// wire is not connected to the measuring pin, so there is nothing to show.
  bool get isMeasured => volts >= 2.5 && volts <= 4.5;

  bool get isLow => isMeasured && volts < lowVolts;

  /// 0 to 4 bars for the battery picture.
  int get bars {
    if (volts >= 4.0) return 4;
    if (volts >= 3.85) return 3;
    if (volts >= 3.7) return 2;
    if (volts >= lowVolts) return 1;
    return 0;
  }

  String get label => isMeasured ? '${volts.toStringAsFixed(2)} V' : '--';
}
