import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:signova/services/store.dart';

void main() {
  late Directory folder;
  late Store store;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('signova');
    store = Store(folder);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  test('gives back what was saved, also after a restart', () async {
    await store.write('settings', {'pause': 2.5, 'name': 'أحمد'});
    expect(await Store(folder).read('settings'), {'pause': 2.5, 'name': 'أحمد'});
  });

  test('nothing saved yet', () async => expect(await store.read('history'), isNull));

  test('many quick saves end with the newest one', () async {
    final writes = [
      for (var i = 0; i < 200; i++) store.write('history', [i]),
    ];
    await Future.wait(writes);
    expect(await store.read('history'), [199]);
    expect(folder.listSync(), hasLength(1), reason: 'no temporary file may stay behind');
  });

  test('a save during another save is not lost', () async {
    final first = store.write('history', List.filled(200000, 1));
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final second = store.write('history', [2]);
    await Future.wait([first, second]);
    expect(await store.read('history'), [2]);
  });

  test('a damaged file is put aside, and saving still works', () async {
    File('${folder.path}/history.json').writeAsStringSync('[{"time": "2026-');
    expect(await store.read('history'), isNull);
    expect(File('${folder.path}/history.json.damaged').existsSync(), isTrue);
    await store.write('history', [1]);
    expect(await store.read('history'), [1]);
  });
}
