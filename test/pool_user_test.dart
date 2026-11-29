import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:test/test.dart';

void main() {
  test('a pool user is read back from its name', () {
    expect(LoopUser.parse('loop-7')?.name, 'loop-7');
    expect(Suit.parse('suit-1')?.name, 'suit-1');
  });

  test('anything else is null, never a throw', () {
    for (final s in [
      'loop-0',
      'loop-07',
      'loop-',
      'loop-1\n',
      'suit-3',
      // Matches the digits, but is too long for an int.
      'loop-99999999999999999999',
    ]) {
      expect(LoopUser.parse(s), isNull, reason: s);
    }
    expect(Suit.parse('suit-99999999999999999999'), isNull);
  });
}
