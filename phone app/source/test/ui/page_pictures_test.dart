import 'package:flutter_test/flutter_test.dart';
import 'package:signova/core/utterance.dart';
import 'package:signova/services/glove_link.dart';

import 'test_app.dart';

/// Draws every screen into build/pictures, on a normal and a small phone and with large text.
/// A part that does not fit on the screen makes these tests fail.
void main() {
  for (final (name, size, textSize) in cases) {
    testWidgets('other screens, $name', (tester) async {
      final now = DateTime.now();
      final app = await TestApp.start(
        tester,
        size: size,
        textSize: textSize,
        settings: {'saveOnline': true, 'aioUsername': 'team30302', 'aioKey': 'locked:yek-doog'},
        history: [
          for (final (i, (signs, english, online, practice)) in const [
            ('ME WANT WATER', 'I want some water.', Online.refused, false),
            ('HELLO FRIEND', 'Hello, my friend!', Online.saved, false),
            ('YES PLEASE', 'Yes, please.', Online.no, true),
            ('ME SICK CALL DOCTOR', 'I feel sick. Call a doctor.', Online.saved, false),
            ('BATHROOM WHERE', 'Where is the bathroom?', Online.saved, false),
          ].indexed)
            Utterance(
              time: now.subtract(Duration(minutes: 7, hours: 13 * i)),
              signs: [
                for (final s in signs.split(' '))
                  SignRecord(
                    s,
                    confidence: practice ? null : 97,
                    decisionMs: practice ? null : 0.9,
                    shownMs: 18,
                  ),
              ],
              english: english,
              practice: practice,
              online: online,
              speechMs: 143,
            ),
        ],
      );
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      await app.picture('${name}_20_history');
      await tester.tap(find.text('Hello, my friend!'));
      await tester.pumpAndSettle();
      await app.picture('${name}_21_details');
      await tester.binding.handlePopRoute(); // the back button
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sentences'));
      await tester.pumpAndSettle();
      await app.picture('${name}_22_sentences');
      await tester.tap(find.text('No, thank you.'));
      await tester.pumpAndSettle();
      await app.picture('${name}_23_edit');
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Talk'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await app.picture('${name}_24_settings');
      await tester.drag(find.text('Phone voice'), const Offset(0, -700));
      await tester.pumpAndSettle();
      await app.picture('${name}_25_settings_end');
      await app.scrollTo(find.text('Test numbers'));
      await tester.tap(find.text('Test numbers'));
      await tester.pumpAndSettle();
      await app.picture('${name}_26_numbers');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await app.model.connect(const GloveDevice(name: 'HC-05', address: '98:D3:31:00:00:01'));
      await tester.pump(const Duration(milliseconds: 100));
      app.bluetooth.send('READY\nBAT:3.92\nWORD:WATER:100:0.214\nWORD:HEL');
      await app.scrollTo(find.text('Glove messages'));
      await tester.tap(find.text('Glove messages'));
      await tester.pumpAndSettle();
      await app.picture('${name}_27_messages');
    });
  }
}
