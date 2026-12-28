import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_model.dart';
import 'services/android.dart';
import 'services/store.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Atkinson Hyperlegible Next',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });

  final phone = AndroidPhone();
  final model = AppModel(
    bluetooth: AndroidBluetooth(),
    voice: AndroidVoice(),
    phone: phone,
    store: Store(await phone.appFolder()),
  );
  runApp(SignovaApp(model: model));
  await model.load();
}
