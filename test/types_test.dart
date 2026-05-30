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

  test('DewbeadType has only event and todo', () {
    expect(DewbeadType.values, [DewbeadType.event, DewbeadType.todo]);
  });

  test('ReviewFlag has only the three code-owned flags', () {
    expect(ReviewFlag.values, [
      ReviewFlag.partialInfo,
      ReviewFlag.inferredDate,
      ReviewFlag.inferredTitle,
    ]);
  });

  test('RecordError equality', () {
    expect(
      const RecordError(ParseError.empty, 'raw'),
      equals(const RecordError(ParseError.empty, 'raw')),
    );
    expect(
      const RecordError(ParseError.empty, 'raw'),
      isNot(equals(const RecordError(ParseError.notADewbead, 'raw'))),
    );
    expect(
      const RecordError(ParseError.empty, 'raw'),
      isNot(equals(const RecordError(ParseError.empty, 'different'))),
    );
  });

  test('ParseResult equality on events + errors', () {
    final a = ParseResult(
      events: [ParsedEvent(type: DewbeadType.event, title: 'x')],
      errors: const [RecordError(ParseError.empty, 'z')],
    );
    final b = ParseResult(
      events: [ParsedEvent(type: DewbeadType.event, title: 'x')],
      errors: const [RecordError(ParseError.empty, 'z')],
    );
    expect(a, equals(b));
  });

  test('ParseResult inequality on events', () {
    final a = ParseResult(
      events: [ParsedEvent(type: DewbeadType.event, title: 'x')],
    );
    final b = ParseResult(
      events: [ParsedEvent(type: DewbeadType.event, title: 'y')],
    );
    expect(a, isNot(equals(b)));
  });

  test('ParseResult inequality on errors', () {
    final a = ParseResult(errors: const [RecordError(ParseError.empty, 'a')]);
    final b = ParseResult(errors: const [RecordError(ParseError.empty, 'b')]);
    expect(a, isNot(equals(b)));
  });
}
