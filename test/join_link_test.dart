import 'package:duel/core/online/join_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('join links: the code from a path or a whole address', () {
    expect(JoinLink.codeIn('/j/AB12CD'), 'AB12CD');
    expect(JoinLink.codeIn('/j/ab12cd/'), 'AB12CD');
    expect(JoinLink.codeIn('https://duel.darkroomcamera.app/j/ab12cd?from=x'), 'AB12CD');
    expect(JoinLink.codeIn('https://duel.dingodigital.app/j/ab12cd'), 'AB12CD', reason: 'the new address');
    expect(JoinLink.codeIn(JoinLink.url('XY34ZW')), 'XY34ZW');
    for (final no in [null, '/', '/j', '/j/', '/j/ABC', '/x/AB12CD', '/j/AB12CD/more', 'nonsense']) {
      expect(JoinLink.codeIn(no), isNull, reason: '$no');
    }
    expect(JoinLink.message('AB12CD'), contains('https://duel.darkroomcamera.app/j/AB12CD'));
  });

  test('a link that arrives waits until taken', () {
    expect(JoinLink.arrived('/settings'), isFalse);
    expect(JoinLink.pending.value, isNull);
    expect(JoinLink.arrived('/j/AB12CD'), isTrue);
    expect(JoinLink.take(), 'AB12CD');
    expect(JoinLink.pending.value, isNull);
  });

  test('friend links: /f/ and a 7-character code', () {
    expect(FriendLink.codeIn('/f/ab12cd3'), 'AB12CD3');
    expect(FriendLink.codeIn(FriendLink.url('XY34ZW5')), 'XY34ZW5');
    expect(FriendLink.codeIn('/j/AB12CD'), isNull);
    expect(JoinLink.codeIn('/f/AB12CD3'), isNull);
    expect(FriendLink.message('XY34ZW5'), contains('https://duel.darkroomcamera.app/f/XY34ZW5'));
  });
}
