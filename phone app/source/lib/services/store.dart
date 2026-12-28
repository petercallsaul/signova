import 'dart:convert';
import 'dart:io';

/// Keeps the app's data in small JSON files in the app's private folder.
class Store {
  Store(this.folder);

  final Directory folder;
  final _next = <String, Object?>{};
  final _writing = <String, Future<void>>{};

  /// Returns null when the file does not exist or cannot be read.
  Future<Object?> read(String name) async {
    final file = _file(name);
    try {
      if (!await file.exists()) return null;
      return jsonDecode(await file.readAsString());
    } on Object {
      // Damaged: keep a copy to look at, and start fresh.
      try {
        await file.rename('${file.path}.damaged');
      } on FileSystemException {
        // Nothing more we can do.
      }
      return null;
    }
  }

  /// Saves [value]. When several saves come quickly, only the newest one is written.
  Future<void> write(String name, Object? value) {
    _next[name] = value;
    return _writing[name] ??= _writeNewest(name).whenComplete(() {
      _writing.remove(name);
    });
  }

  Future<void> _writeNewest(String name) async {
    // Let the current work finish first, so quick changes become one save.
    await Future<void>.value();
    while (_next.containsKey(name)) {
      final text = jsonEncode(_next.remove(name));
      // Write to a second file and swap, so a crash never leaves half a file.
      final temporary = File('${_file(name).path}.new');
      await temporary.writeAsString(text, flush: true);
      await temporary.rename(_file(name).path);
    }
  }

  File _file(String name) => File('${folder.path}/$name.json');
}
