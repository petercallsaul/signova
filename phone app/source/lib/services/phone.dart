/// Small things only Android itself can do.
/// The real one is in android.dart, the tests use a fake.
abstract class Phone {
  Future<void> keepScreenOn(bool on);

  /// Short buzzes, so a signer who cannot hear knows that the phone understood.
  Future<void> vibrate({required int times});

  /// True when the media volume is at zero.
  Future<bool> soundIsOff();

  /// Lets the user choose where to save a file. Returns false if they cancelled.
  Future<bool> saveFile(String name, String text);

  Future<void> openVoiceSettings();

  /// Encrypts a secret with a key that never leaves this phone.
  Future<String> lock(String secret);

  /// Returns an empty text if the secret cannot be read any more.
  Future<String> unlock(String locked);
}
