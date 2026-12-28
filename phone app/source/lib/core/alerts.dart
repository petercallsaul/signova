import '../services/cloud_log.dart' show CloudState;
import '../services/glove_link.dart' show BluetoothState, LinkTrouble;
import '../services/speaker.dart' show VoiceState;
import 'battery.dart';

enum AlertKind {
  bluetoothOff,
  bluetoothNotAllowed,
  batteryLow,
  gloveUnreadable,
  gloveSilent,
  soundOff,
  noVoice,
  voiceNeedsInternet,
  wrongKey,
  noFeed,
}

/// A warning on the talk screen.
class Alert {
  const Alert(this.kind, this.title, this.help);
  final AlertKind kind;
  final String title;
  final String help;
}

/// All warnings that apply right now, the most urgent one first.
/// A signer who cannot hear must be able to see when the phone is not speaking.
List<Alert> activeAlerts({
  BluetoothState bluetooth = BluetoothState.ready,
  Battery? battery,
  LinkTrouble? trouble,
  bool soundOff = false,
  VoiceState voice = VoiceState.ready,
  CloudState cloud = CloudState.off,
}) => [
  if (bluetooth == BluetoothState.off)
    const Alert(
      AlertKind.bluetoothOff,
      'The phone\'s Bluetooth is off',
      'The glove cannot connect without it.',
    ),
  if (bluetooth == BluetoothState.noPermission)
    const Alert(
      AlertKind.bluetoothNotAllowed,
      'Signova may not use Bluetooth',
      'Allow "Nearby devices" to connect the glove.',
    ),
  if (battery != null && battery.isLow)
    Alert(
      AlertKind.batteryLow,
      'Glove battery is low: ${battery.label}',
      'Charge it before it switches off.',
    ),
  if (trouble == LinkTrouble.unreadable)
    const Alert(
      AlertKind.gloveUnreadable,
      'The glove\'s messages are unreadable',
      'The HC-05 and the glove must both use 9600 baud.',
    ),
  if (trouble == LinkTrouble.silent)
    const Alert(
      AlertKind.gloveSilent,
      'Connected, but the glove is silent',
      'Check its power and the wire from PA9 to RXD on the HC-05.',
    ),
  if (soundOff)
    const Alert(
      AlertKind.soundOff,
      'The phone\'s volume is off',
      'Nobody can hear the speech. Press volume up.',
    ),
  if (voice == VoiceState.missing)
    const Alert(
      AlertKind.noVoice,
      'This phone has no English voice',
      'Install one in the phone\'s speech settings.',
    ),
  if (voice == VoiceState.needsInternet)
    const Alert(
      AlertKind.voiceNeedsInternet,
      'The voice needs the internet',
      'Install the offline English voice in the speech settings.',
    ),
  if (cloud == CloudState.wrongKey)
    const Alert(
      AlertKind.wrongKey,
      'Adafruit IO refused the key',
      'Check the username and the key in Settings.',
    ),
  if (cloud == CloudState.noFeed)
    const Alert(AlertKind.noFeed, 'Adafruit IO cannot find the feed', 'Check the feed name in Settings.'),
];
