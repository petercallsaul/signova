import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:signova/services/glove_link.dart';

import '../fakes.dart';

const hc05 = GloveDevice(name: 'HC-05', address: '98:D3:31:00:00:01');

void main() {
  late FakeBluetooth bluetooth;
  late GloveLink glove;
  late List<String> lines;

  /// Runs [body] with a clock the test controls.
  void timed(void Function(FakeAsync time) body) => fakeAsync((time) {
    bluetooth = FakeBluetooth();
    lines = [];
    glove = GloveLink(bluetooth, onLine: lines.add);
    body(time);
    glove.dispose();
  });

  test('connects and hands over the lines', () {
    timed((time) {
      glove.connect(hc05);
      expect(glove.state, LinkState.connecting);
      time.flushMicrotasks();
      expect(glove.state, LinkState.connected);
      bluetooth.send('WORD:WATER:100');
      bluetooth.send(':0.214\nBAT:3.92\n');
      expect(lines, ['WORD:WATER:100:0.214', 'BAT:3.92']);
    });
  });

  test('connects again after the connection was lost', () {
    timed((time) {
      glove.connect(hc05);
      time.flushMicrotasks();
      bluetooth.send('WORD:WA'); // cut off in the middle
      bluetooth.breakConnection();
      expect(glove.state, LinkState.retrying);
      time.elapse(const Duration(seconds: 1));
      expect(glove.state, LinkState.connected);
      bluetooth.send('BAT:3.90\n');
      expect(lines, ['BAT:3.90']);
    });
  });

  test('keeps trying while the glove is switched off, then connects', () {
    timed((time) {
      bluetooth.gloveIsOn = false;
      glove.connect(hc05);
      time.elapse(const Duration(seconds: 60));
      expect(glove.state, LinkState.retrying);
      expect(bluetooth.opened.length, inInclusiveRange(10, 20));
      bluetooth.gloveIsOn = true;
      time.elapse(const Duration(seconds: 6));
      expect(glove.state, LinkState.connected);
      expect(glove.failures, 0);
    });
  });

  test('stops trying after the user disconnects', () {
    timed((time) {
      bluetooth.gloveIsOn = false;
      glove.connect(hc05);
      time.elapse(const Duration(seconds: 3));
      glove.disconnect();
      final tries = bluetooth.opened.length;
      time.elapse(const Duration(minutes: 5));
      expect(bluetooth.opened.length, tries);
      expect((glove.state, glove.glove), (LinkState.disconnected, null));
    });
  });

  test('ignores late news after the user disconnected', () {
    timed((time) {
      glove.connect(hc05);
      glove.disconnect();
      time.flushMicrotasks(); // "opened" arrives only now
      expect(glove.state, LinkState.disconnected);
      bluetooth.send('BAT:3.90\n');
      bluetooth.breakConnection();
      time.elapse(const Duration(minutes: 1));
      expect((glove.state, lines.length), (LinkState.disconnected, 0));
    });
  });

  test('a phone that throws an error counts as a failed try', () {
    timed((time) {
      bluetooth.openThrows = true;
      glove.connect(hc05);
      time.flushMicrotasks();
      expect(glove.state, LinkState.retrying);
      bluetooth.openThrows = false;
      time.elapse(const Duration(seconds: 1));
      expect(glove.state, LinkState.connected);
    });
  });

  test('tryNow does not wait for the next try', () {
    timed((time) {
      bluetooth.gloveIsOn = false;
      glove.connect(hc05);
      time.elapse(const Duration(seconds: 20));
      bluetooth.gloveIsOn = true;
      glove.tryNow();
      time.flushMicrotasks();
      expect(glove.state, LinkState.connected);
      final opened = bluetooth.opened.length;
      time.elapse(const Duration(seconds: 20)); // the planned try must be gone
      expect(bluetooth.opened.length, opened);
    });
  });

  test('warns when the glove says nothing for 25 seconds', () {
    timed((time) {
      glove.connect(hc05);
      time.elapse(const Duration(seconds: 24));
      expect(glove.trouble, isNull);
      time.elapse(const Duration(seconds: 2));
      expect(glove.trouble, LinkTrouble.silent);
      bluetooth.send('BAT:3.90\n');
      expect(glove.trouble, isNull);
    });
  });

  test('a battery line every 10 seconds is enough to stay quiet', () {
    timed((time) {
      glove.connect(hc05);
      for (var i = 0; i < 12; i++) {
        time.elapse(const Duration(seconds: 10));
        bluetooth.send('BAT:3.90\n');
        expect(glove.trouble, isNull);
      }
    });
  });

  test('warns when only noise arrives, as with a wrong baud rate', () {
    timed((time) {
      glove.connect(hc05);
      time.flushMicrotasks();
      bluetooth.sendBytes(List.generate(200, (i) => 128 + (i * 37) % 128));
      expect(glove.trouble, LinkTrouble.unreadable);
      bluetooth.send('\nBAT:3.90\n');
      expect(glove.trouble, isNull);
    });
  });

  test('knows which paired device is probably the glove', () {
    GloveDevice named(String name) => GloveDevice(name: name, address: '');
    for (final name in ['HC-05', 'hc05', 'HC-06', 'Signova', 'linvor']) {
      expect(named(name).looksLikeGlove, isTrue, reason: name);
    }
    expect(named('JBL Flip 5').looksLikeGlove, isFalse);
  });
}
