import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 3, 10, 9, 0); // Tuesday

  // Resolve a single-record document and return its sole event.
  ParsedEvent ok(String line) {
    final r = parseDewbead(line, now);
    expect(r.errors, isEmpty, reason: '$line -> errors ${r.errors}');
    expect(r.events, hasLength(1), reason: '$line -> ${r.events}');
    return r.events.single;
  }

  final cases = <(String, ParsedEvent)>[
    (
      'Et+1/15:00>회의',
      ParsedEvent(
        type: DewbeadType.event,
        title: '회의',
        start: DateTime(2026, 3, 11, 15, 0),
      ),
    ),
    (
      'Et+1/15:00~+1h>회의',
      ParsedEvent(
        type: DewbeadType.event,
        title: '회의',
        start: DateTime(2026, 3, 11, 15, 0),
        end: DateTime(2026, 3, 11, 16, 0),
      ),
    ),
    (
      'Et/n+1h>콜',
      ParsedEvent(
        type: DewbeadType.event,
        title: '콜',
        start: DateTime(2026, 3, 10, 10, 0),
      ),
    ),
    (
      'Et/n+30m>도착',
      ParsedEvent(
        type: DewbeadType.event,
        title: '도착',
        start: DateTime(2026, 3, 10, 9, 30),
      ),
    ),
    (
      'Et/n+1d1h>픽업',
      ParsedEvent(
        type: DewbeadType.event,
        title: '픽업',
        start: DateTime(2026, 3, 11, 10, 0),
      ),
    ),
    (
      'Et+1/14:00~+2h>미팅',
      ParsedEvent(
        type: DewbeadType.event,
        title: '미팅',
        start: DateTime(2026, 3, 11, 14, 0),
        end: DateTime(2026, 3, 11, 16, 0),
      ),
    ),
    (
      'Ew.fri/19:00~+85m@소극장>공연',
      ParsedEvent(
        type: DewbeadType.event,
        title: '공연',
        location: '소극장',
        start: DateTime(2026, 3, 13, 19, 0),
        end: DateTime(2026, 3, 13, 20, 25),
      ),
    ),
    (
      'Ew+3.thu>워크숍',
      ParsedEvent(
        type: DewbeadType.event,
        title: '워크숍',
        isAllDay: true,
        start: DateTime(2026, 4, 2),
      ),
    ),
    (
      'Ew+1.mon>',
      ParsedEvent(
        type: DewbeadType.event,
        title: '',
        isAllDay: true,
        start: DateTime(2026, 3, 16),
        review: {ReviewFlag.partialInfo},
      ),
    ),
    (
      'Et+3>정산',
      ParsedEvent(
        type: DewbeadType.event,
        title: '정산',
        isAllDay: true,
        start: DateTime(2026, 3, 13),
      ),
    ),
    (
      'Et/22:00>밤샘',
      ParsedEvent(
        type: DewbeadType.event,
        title: '밤샘',
        start: DateTime(2026, 3, 10, 22, 0),
      ),
    ),
    (
      'Tmo+1.17>정기검진',
      ParsedEvent(
        type: DewbeadType.todo,
        title: '정기검진',
        isAllDay: true,
        end: DateTime(2026, 4, 17),
      ),
    ),
    (
      'Tmo.5>회비',
      ParsedEvent(
        type: DewbeadType.todo,
        title: '회비',
        isAllDay: true,
        end: DateTime(2026, 3, 5),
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
    (
      'Et+1/22:00~t+2/02:00>마감조',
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

  test('golden multi: 회의 + 보고서', () {
    final r = parseDewbead('Et+1/15:00>회의;;Tw.fri>보고서', now);
    expect(r.errors, isEmpty);
    expect(r.events, [
      ParsedEvent(
        type: DewbeadType.event,
        title: '회의',
        start: DateTime(2026, 3, 11, 15, 0),
      ),
      ParsedEvent(
        type: DewbeadType.todo,
        title: '보고서',
        isAllDay: true,
        end: DateTime(2026, 3, 13),
      ),
    ]);
  });

  test('golden multi: 회비 + 모임 (next month)', () {
    final r = parseDewbead('Tmo+1.1>회비;;Emo+1.5>모임', now);
    expect(r.errors, isEmpty);
    expect(r.events, [
      ParsedEvent(
        type: DewbeadType.todo,
        title: '회비',
        isAllDay: true,
        end: DateTime(2026, 4, 1),
      ),
      ParsedEvent(
        type: DewbeadType.event,
        title: '모임',
        isAllDay: true,
        start: DateTime(2026, 4, 5),
      ),
    ]);
  });

  test('golden: N is no schedule', () {
    final r = parseDewbead('N', now);
    expect(r.events, isEmpty);
    expect(r.errors, isEmpty);
  });
}
