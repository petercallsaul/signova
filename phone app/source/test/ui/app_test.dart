import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:signova/core/utterance.dart';
import 'package:signova/services/glove_link.dart';
import 'package:signova/services/speaker.dart';

import 'test_app.dart';

/// Uses the app the way a person does: tapping, reading and going back.
void main() {
  testWidgets('connect, sign, take out a wrong sign, speak', (tester) async {
    final app = await TestApp.start(tester);
    await app.connect();
    expect(find.text('Connected to HC-05'), findsOneWidget);

    await app.sign('ME');
    await app.sign('WANT', confidence: 66);
    expect(find.text('66%'), findsOneWidget);
    await app.sign('SORRY');
    await app.sign('WATER');
    await tester.tap(find.text('SORRY'));
    await tester.pump();
    expect(find.text('SORRY'), findsNothing);
    await tester.tap(find.text('Speak now'));
    await tester.pumpAndSettle();
    expect(app.voice.said, ['I want some water.']);
    expect(find.text('I want some water.'), findsOneWidget);
    expect(find.text('ME  WANT  WATER'), findsOneWidget);
  });

  testWidgets('the sentence is spoken by itself after the pause, not before', (tester) async {
    final app = await TestApp.start(tester);
    await app.connect();
    await app.sign('DOCTOR');
    await app.sign('WHERE');
    await tester.pump(const Duration(milliseconds: 1500));
    expect(app.voice.said, isEmpty);
    await tester.pump(const Duration(milliseconds: 600));
    expect(app.voice.said, ['Where is the doctor?']);
  });

  testWidgets('Clear throws the signs away and nothing is spoken', (tester) async {
    final app = await TestApp.start(tester);
    await app.connect();
    await app.sign('ME');
    await tester.tap(find.text('Clear'));
    await tester.pump(const Duration(seconds: 5));
    expect(app.voice.said, isEmpty);
    expect(find.text('Make a sign'), findsOneWidget);
  });

  testWidgets('without permission or Bluetooth the sheet says what to do', (tester) async {
    final app = await TestApp.start(tester, before: (app) => app.bluetooth.now = BluetoothState.noPermission);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    app.bluetooth.permissionAnswer = false;
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(find.text('Allow'), findsOneWidget); // refused: the user can still change their mind
    app.bluetooth.permissionAnswer = true;
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your glove'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    app.bluetooth.now = BluetoothState.off;
    await tester.tap(find.text('Glove not connected'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Switch on Bluetooth'));
    await tester.pumpAndSettle();
    expect(find.text('HC-05'), findsOneWidget);
  });

  testWidgets('the glove is at the top of the list, and a missing one can be paired', (tester) async {
    final app = await TestApp.start(tester);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('HC-05')).dy, lessThan(tester.getTopLeft(find.text('JBL Flip')).dy));
    await tester.tap(find.text('Pair a new glove'));
    expect(app.bluetooth.settingsOpened, 1);
    // Paired in the settings: the list is new when the user comes back.
    app.bluetooth.paired = [
      ...app.bluetooth.paired,
      const GloveDevice(name: 'Signova', address: '98:D3:31:00:00:02', isSerial: true),
    ];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('98:D3:31:00:00:02'), findsOneWidget);
  });

  testWidgets('practice always says that it is not the glove', (tester) async {
    final app = await TestApp.start(tester);
    await tester.tap(find.text('Try without it'));
    await tester.pumpAndSettle();
    const warning = 'Practice: signs come from the buttons, not from the glove.';
    expect(find.text(warning), findsOneWidget);
    await tester.tap(find.text('HELLO'));
    await tester.tap(find.text('FRIEND'));
    await app.pause();
    expect(find.text('Hello, my friend!'), findsOneWidget);
    expect(find.text(warning), findsOneWidget);
    expect(find.text('Practice'), findsOneWidget); // also below the sentence
    await tester.tap(find.text('End'));
    await tester.pumpAndSettle();
    expect(find.text('Connect your glove'), findsOneWidget);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.textContaining('HELLO FRIEND, practice'), findsOneWidget);
  });

  testWidgets('the large page follows new sentences', (tester) async {
    final app = await TestApp.start(tester);
    await app.connect();
    await app.sign('YES');
    await app.sign('PLEASE');
    await app.pause();
    await tester.tap(find.byTooltip('Show in large letters'));
    await tester.pumpAndSettle();
    await app.sign('PLEASE');
    await app.sign('STOP');
    expect(find.text('PLEASE STOP'), findsOneWidget);
    await app.pause();
    expect(find.text('Please stop.'), findsOneWidget);
    await tester.tap(find.byTooltip('Turn the text to the other person'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Speak now'), findsOneWidget);
  });

  testWidgets('add, change and delete a sentence', (tester) async {
    final app = await TestApp.start(tester);
    await tester.tap(find.text('Sentences'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a sentence'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Choose at least one sign.'), findsOneWidget);
    expect(find.text('Write what the phone should say.'), findsOneWidget);

    await tester.tap(find.widgetWithText(ActionChip, 'HELLO'));
    await tester.tap(find.widgetWithText(ActionChip, 'FRIEND'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'What the phone says'), 'Hi!');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('These signs already say "Hello, my friend!"'), findsOneWidget);

    await tester.tap(find.widgetWithText(ActionChip, 'PLEASE'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Listen'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(app.voice.said, ['Hi!']);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(app.model.book.sentences['HELLO FRIEND PLEASE'], 'Hi!');

    await tester.tap(find.text('Yes, please.'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete this sentence'));
    await tester.pumpAndSettle();
    expect(find.text('Yes, please.'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Yes, please.'), findsOneWidget);
  });

  testWidgets('a new sign name is written the way the glove sends it', (tester) async {
    await TestApp.start(tester);
    await tester.tap(find.text('Sentences'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a sentence'));
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, 'Another sign');
    await tester.scrollUntilVisible(field, 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(field, 'good morning');
    await tester.tap(find.byTooltip('Add this sign'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 900));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'GOOD-MORNING'), findsOneWidget);
  });

  testWidgets('Adafruit IO: wrong key, missing feed and success are explained', (tester) async {
    final app = await TestApp.start(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save online'));
    await tester.pumpAndSettle();
    final button = find.text('Save and check');
    await app.scrollTo(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Fill in the username, the feed and the key.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Adafruit IO username'), ' team30302 ');
    await tester.enterText(find.widgetWithText(TextField, 'Adafruit IO key'), 'key');
    app.cloudAnswer = 401;
    await tester.pumpAndSettle();
    await app.scrollTo(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Adafruit IO refused the username or the key.'), findsOneWidget);
    app.cloudAnswer = 404;
    await tester.tap(button);
    await tester.pumpAndSettle();
    app.cloudAnswer = 200;
    await app.scrollTo(find.text('Make this feed'));
    await tester.tap(find.text('Make this feed'));
    await tester.pumpAndSettle();
    expect(find.text('Connected. New words are saved in "signova-words".'), findsOneWidget);
    expect(app.model.settings.aioUsername, 'team30302');
  });

  testWidgets('history: say again, details, delete and undo, save as a table', (tester) async {
    final app = await TestApp.start(
      tester,
      history: [
        Utterance(
          time: DateTime.now(),
          signs: [SignRecord('WANT', confidence: 66), SignRecord('WHAT', confidence: 100)],
          english: 'What do you want?',
        ),
      ],
    );
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Say it again'));
    await tester.pumpAndSettle();
    expect(app.voice.said, ['What do you want?']);
    await tester.tap(find.text('What do you want?'));
    await tester.pumpAndSettle();
    expect(find.text('66%'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('What the phone says is kept here.'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save as a table (CSV)'));
    await tester.pumpAndSettle();
    expect(app.phone.files.values.single, contains('WANT WHAT,What do you want?,66 100'));
  });

  testWidgets('a phone without an English voice says so and opens the right settings', (tester) async {
    final app = await TestApp.start(tester);
    app.voice.emit(const VoiceMissing());
    await tester.pump();
    expect(find.text('This phone has no English voice'), findsOneWidget);
    await tester.tap(find.text('Open'));
    expect(app.phone.voiceSettingsOpened, 1);
  });

  // The same rules Google's accessibility scanner uses.
  for (final (name, size, textSize) in cases) {
    testWidgets('buttons are large enough, named and readable, $name', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await TestApp.start(tester, size: size, textSize: textSize, lessMotion: true);
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await check();
      await app.connect();
      app.bluetooth.send('BAT:3.41\n');
      await app.sign('ME');
      await app.sign('WANT', confidence: 66);
      await check();
      await app.pause();
      await check();
      for (final page in ['History', 'Sentences']) {
        await tester.tap(find.text(page).last);
        await tester.pumpAndSettle();
        await check();
      }
      semantics.dispose();
    });
  }
}
