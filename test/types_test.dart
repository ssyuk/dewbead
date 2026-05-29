import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  test('ParsedEvent equality is order-independent on review set', () {
    final a = ParsedEvent(
      type: DewbeadType.event,
      title: 'x',
      review: {ReviewFlag.inferredDate, ReviewFlag.partialInfo},
    );
    final b = ParsedEvent(
      type: DewbeadType.event,
      title: 'x',
      review: {ReviewFlag.partialInfo, ReviewFlag.inferredDate},
    );
    expect(a, equals(b));
  });

  test('ParsedEvent inequality on a field', () {
    final a = ParsedEvent(type: DewbeadType.event, title: 'x');
    final b = ParsedEvent(type: DewbeadType.event, title: 'y');
    expect(a, isNot(equals(b)));
  });

  test('Ok/Err equality', () {
    expect(const Ok<int>(1), equals(const Ok<int>(1)));
    expect(
      const Err<int>(ParseError.empty, 'raw'),
      equals(const Err<int>(ParseError.empty, 'raw')),
    );
    expect(
      const Ok<int>(1),
      isNot(equals(const Err<int>(ParseError.empty, ''))),
    );
  });
}
