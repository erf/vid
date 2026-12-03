import 'package:test/test.dart';
import 'package:vid/bindings.dart';
import 'package:vid/mode_bindings.dart';

void main() {
  test('MatchKeys none, partial, and match for key bindings', () {
    final bindings = ModeBindings({'a': true, 'bc': true, 'abc': true});
    expect(bindings.match('c'), (KeyMatch.none, null));
    expect(bindings.match('b'), (KeyMatch.partial, null));
    expect(bindings.match('ab'), (KeyMatch.partial, null));
    expect(bindings.match('a'), (KeyMatch.match, true));
  });

  test('MatchKeys fallback for unmatched keys', () {
    final bindings = ModeBindings({'a': 'matched'}, fallback: 'fallback');
    expect(bindings.match('a'), (KeyMatch.match, 'matched'));
    expect(bindings.match('x'), (KeyMatch.match, 'fallback'));
  });

  test('MatchKeys no fallback returns none', () {
    final bindings = ModeBindings<String>({'a': 'matched'});
    expect(bindings.match('a'), (KeyMatch.match, 'matched'));
    expect(bindings.match('x'), (KeyMatch.none, null));
  });

  test('no binding is a prefix of a longer binding in the same mode', () {
    // match() prefers a full match, so a prefix key would hide the longer
    // binding. Escape sequences are parsed as whole keys and are exempt.
    for (final MapEntry(key: mode, value: b) in keyBindings.entries) {
      final keys = b.bindings.keys.where((k) => !k.startsWith('\x1b'));
      for (final k in keys) {
        for (final other in b.bindings.keys) {
          expect(
            other == k || !other.startsWith(k),
            isTrue,
            reason: '$mode: "$k" hides "$other"',
          );
        }
      }
    }
  });
}
