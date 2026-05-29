import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 3, 10, 9, 0); // Tuesday

  ParsedEvent ok(String line) {
    final r = parseDewbead(line, now);
    expect(r, isA<Ok<ParsedEvent>>(), reason: '$line -> $r');
    return (r as Ok<ParsedEvent>).value;
  }

  final cases = <(String, ParsedEvent)>[
    (
      'Et+1d15:00>회의',
      ParsedEvent(
        type: DewbeadType.event,
        title: '회의',
        start: DateTime(2026, 3, 11, 15, 0),
      ),
    ),
    (
      'Et+1d15:00~+1h>회의',
      ParsedEvent(
        type: DewbeadType.event,
        title: '회의',
        start: DateTime(2026, 3, 11, 15, 0),
        end: DateTime(2026, 3, 11, 16, 0),
      ),
    ),
    (
      'En+1h>콜',
      ParsedEvent(
        type: DewbeadType.event,
        title: '콜',
        start: DateTime(2026, 3, 10, 10, 0),
      ),
    ),
    (
      'En+30m>도착',
      ParsedEvent(
        type: DewbeadType.event,
        title: '도착',
        start: DateTime(2026, 3, 10, 9, 30),
      ),
    ),
    (
      'En+1d1h>픽업',
      ParsedEvent(
        type: DewbeadType.event,
        title: '픽업',
        start: DateTime(2026, 3, 11, 10, 0),
      ),
    ),
    (
      'Et+1d14:00~16:00>미팅',
      ParsedEvent(
        type: DewbeadType.event,
        title: '미팅',
        start: DateTime(2026, 3, 11, 14, 0),
        end: DateTime(2026, 3, 11, 16, 0),
      ),
    ),
    (
      'Et.fri19:00~+85m@소극장>공연',
      ParsedEvent(
        type: DewbeadType.event,
        title: '공연',
        location: '소극장',
        start: DateTime(2026, 3, 13, 19, 0),
        end: DateTime(2026, 3, 13, 20, 25),
      ),
    ),
    (
      'Et+3w.thu>워크숍',
      ParsedEvent(
        type: DewbeadType.event,
        title: '워크숍',
        isAllDay: true,
        start: DateTime(2026, 4, 2),
      ),
    ),
    (
      'Et+1w.mon>',
      ParsedEvent(
        type: DewbeadType.event,
        title: '',
        isAllDay: true,
        start: DateTime(2026, 3, 16),
        review: {ReviewFlag.partialInfo},
      ),
    ),
    (
      'Et+3d>정산',
      ParsedEvent(
        type: DewbeadType.event,
        title: '정산',
        isAllDay: true,
        start: DateTime(2026, 3, 13),
      ),
    ),
    (
      'T03-15>제출',
      ParsedEvent(
        type: DewbeadType.todo,
        title: '제출',
        isAllDay: true,
        end: DateTime(2026, 3, 15),
        review: {ReviewFlag.inferredDate},
      ),
    ),
    (
      'T2026-03-15>제출',
      ParsedEvent(
        type: DewbeadType.todo,
        title: '제출',
        isAllDay: true,
        end: DateTime(2026, 3, 15),
      ),
    ),
    ('N', ParsedEvent(type: DewbeadType.none, title: null)),
    // beyond §9 — ClockEndpoint midnight rollover (spec §5).
    (
      'Et+1d22:00~02:00>마감조',
      ParsedEvent(
        type: DewbeadType.event,
        title: '마감조',
        start: DateTime(2026, 3, 11, 22, 0),
        end: DateTime(2026, 3, 12, 2, 0),
      ),
    ),
  ];

  for (final (line, want) in cases) {
    test('golden: $line', () => expect(ok(line), equals(want)));
  }
}
