import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:signova/app_model.dart';
import 'package:signova/core/utterance.dart';
import 'package:signova/services/store.dart';
import 'package:signova/ui/app.dart';

import '../fakes.dart';

/// The phones that every screen is drawn on.
const cases = [
  ('normal', TestApp.normalPhone, 1.0),
  ('small', TestApp.smallPhone, 1.0),
  ('large_text', TestApp.normalPhone, 2.0),
];

/// The whole app on a phone screen, with a simulated glove, voice and phone.
class TestApp {
  TestApp._(this.tester);

  final WidgetTester tester;
  final folder = Directory.systemTemp.createTempSync('signova_test');
  final bluetooth = FakeBluetooth();
  final voice = FakeVoice();
  final phone = FakePhone();
  int cloudAnswer = 200;
  late final AppModel model = AppModel(
    bluetooth: bluetooth,
    voice: voice,
    phone: phone,
    store: Store(folder),
    client: MockClient((_) async => http.Response('{}', cloudAnswer)),
  );

  static const normalPhone = Size(390, 844);
  static const smallPhone = Size(320, 568);

  static Future<TestApp> start(
    WidgetTester tester, {
    Size size = normalPhone,
    double textSize = 1,
    bool lessMotion = false,
    Map<String, Object?>? settings,
    List<Utterance> history = const [],
    void Function(TestApp app)? before,
  }) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = size * 2;
    tester.platformDispatcher.textScaleFactorTestValue = textSize;
    tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
      disableAnimations: lessMotion,
    );
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    final app = TestApp._(tester);
    before?.call(app);
    if (settings != null) {
      File('${app.folder.path}/settings.json').writeAsStringSync(jsonEncode(settings));
    }
    if (history.isNotEmpty) {
      final rows = [for (final u in history) u.toJson()];
      File('${app.folder.path}/history.json').writeAsStringSync(jsonEncode(rows));
    }
    final model = app.model; // made here, so its timers follow the clock of the test
    await tester.runAsync(model.load); // reading files needs the real clock
    addTearDown(() {
      model.dispose();
      app.folder.deleteSync(recursive: true);
    });
    await tester.pumpWidget(RepaintBoundary(child: SignovaApp(model: app.model)));
    await tester.pump(const Duration(milliseconds: 400));
    return app;
  }

  /// Connects to the simulated HC-05 the way a user does.
  Future<void> connect() async {
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('HC-05'));
    await tester.pumpAndSettle();
  }

  /// The glove recognises a sign.
  Future<void> sign(String name, {int confidence = 100}) async {
    bluetooth.send('WORD:$name:$confidence:0.900\n');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Scrolls the page until [finder] can be tapped.
  Future<void> scrollTo(Finder finder) async {
    await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
  }

  /// Wait long enough for the sentence to be spoken.
  Future<void> pause() async {
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Saves what is on the screen in build/pictures.
  Future<void> picture(String name) async {
    await tester.runAsync(() async {
      final screen = tester.firstRenderObject(find.byType(RepaintBoundary)) as RenderRepaintBoundary;
      final image = await screen.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/pictures/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(png!.buffer.asUint8List());
    });
  }
}
