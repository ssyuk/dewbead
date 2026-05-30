import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 3, 10, 9, 0);

  test('single record resolves into events', () {
    final r = parseDewbead('Et+1/15:00>회의', now);
    expect(r.errors, isEmpty);
    expect(r.events.single.start, DateTime(2026, 3, 11, 15, 0));
  });

  test('N yields empty events and errors', () {
    final r = parseDewbead('N', now);
    expect(r.events, isEmpty);
    expect(r.errors, isEmpty);
  });

  test('blank document surfaces a single empty error', () {
    final r = parseDewbead('   ', now);
    expect(r.events, isEmpty);
    expect(r.errors.single.reason, ParseError.empty);
  });

  test('multi-record resolves all, in order', () {
    final r = parseDewbead('Et+1/15:00>회의;;Tw.fri>보고서', now);
    expect(r.errors, isEmpty);
    expect(r.events, hasLength(2));
    expect(r.events[0].start, DateTime(2026, 3, 11, 15, 0));
    expect(r.events[1].end, DateTime(2026, 3, 13)); // Friday, all-day todo
  });

  test('partial failure surfaces in errors, good records still in events', () {
    final r = parseDewbead('Et+1/15:00>회의;;쓰레기', now);
    expect(r.events.single.title, '회의');
    expect(r.errors.single.reason, ParseError.notADewbead);
    expect(r.errors.single.rawInput, '쓰레기');
  });

  test('inferredTitle propagated via sourceText to each record', () {
    final r = parseDewbead('Et+1/15:00>미팅', now, sourceText: '내일 회의');
    expect(r.events.single.review, contains(ReviewFlag.inferredTitle));
  });
}
