import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 3, 10, 9, 0);

  test('Ok path resolves', () {
    final r = parseDewbead('Et+1d15:00>회의', now);
    expect(r, isA<Ok<ParsedEvent>>());
    expect((r as Ok<ParsedEvent>).value.start, DateTime(2026, 3, 11, 15, 0));
  });

  test('Err path carries reason + raw input', () {
    final r = parseDewbead('Et+1d', now);
    expect(r, isA<Err<ParsedEvent>>());
    final e = r as Err<ParsedEvent>;
    expect(e.reason, ParseError.missingTitleMarker);
    expect(e.rawInput, 'Et+1d');
  });

  test('inferredTitle propagated via sourceText', () {
    final r = parseDewbead('Et+1d15:00>미팅', now, sourceText: '내일 회의');
    expect(
      (r as Ok<ParsedEvent>).value.review,
      contains(ReviewFlag.inferredTitle),
    );
  });
}
