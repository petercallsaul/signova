import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

/// Draws every screen into build/pictures, on a normal and a small phone and with large text.
/// A part that does not fit on the screen makes these tests fail.
void main() {
  for (final (name, size, textSize) in cases) {
    testWidgets('talk screens, $name', (tester) async {
      final app = await TestApp.start(tester, size: size, textSize: textSize);
      await app.picture('${name}_01_start');

      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      await app.picture('${name}_02_choose_glove');
      await tester.tap(find.text('HC-05'));
      await tester.pumpAndSettle();
      app.bluetooth.send('BAT:3.92\n');
      await tester.pump();
      await app.picture('${name}_03_connected');

      app.voice.finishesByItself = false;
      await app.sign('ME', confidence: 97);
      await app.sign('WANT', confidence: 74);
      await app.sign('WATER', confidence: 99);
      await app.picture('${name}_04_signing');
      await app.pause();
      await app.picture('${name}_05_spoken');

      app.bluetooth.send('BAT:3.41\n');
      await app.sign('ME', confidence: 96);
      await app.sign('SICK', confidence: 88);
      await app.sign('CALL', confidence: 91);
      await app.sign('DOCTOR', confidence: 98);
      await app.picture('${name}_06_low_battery');
      await app.pause();
      await tester.tap(find.byTooltip('Show in large letters'));
      await tester.pumpAndSettle();
      await app.picture('${name}_07_large');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      app.bluetooth.gloveIsOn = false;
      app.bluetooth.breakConnection();
      await tester.pump(const Duration(milliseconds: 300));
      await app.picture('${name}_08_lost');
      await app.model.disconnect();
      app.model.startPractice();
      app.model.practiceSign('HELLO');
      app.model.practiceSign('FRIEND');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await app.picture('${name}_09_practice');
      await app.pause();
      await app.picture('${name}_10_practice_spoken');
      app.model.setWordByWord(true);
      app.model.practiceSign('THANK-YOU');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await app.picture('${name}_11_word_by_word');
    });
  }
}
