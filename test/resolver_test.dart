import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 3, 10, 9, 0); // Tuesday, local

  DewbeadAst ev(DateSpec when, {EndpointSpec? end, String title = 'x'}) =>
      DewbeadAst(
        type: DewbeadType.event,
        when: when,
        endpoint: end,
        title: title,
      );

  group('today anchor', () {
    test('offset day + clock', () {
      final e = resolve(
        ev(
          const TodayAnchor(
            offset: 1,
            offsetUnit: DateUnit.day,
            clock: Clock(15, 0),
          ),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 3, 11, 15, 0));
      expect(e.isAllDay, isFalse);
    });
    test('weekday in current week (Monday start)', () {
      final e = resolve(
        ev(const TodayAnchor(weekday: Weekday.fri, clock: Clock(19, 0))),
        now,
      );
      expect(e.start, DateTime(2026, 3, 13, 19, 0));
    });
    test('week offset + weekday, all-day', () {
      final e = resolve(
        ev(
          const TodayAnchor(
            offset: 3,
            offsetUnit: DateUnit.week,
            weekday: Weekday.thu,
          ),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 4, 2));
      expect(e.isAllDay, isTrue);
    });
    test('past weekday (t.mon while Tue) computed as-is', () {
      final e = resolve(ev(const TodayAnchor(weekday: Weekday.mon)), now);
      expect(e.start, DateTime(2026, 3, 9));
    });
  });

  group('now anchor', () {
    test('hour add', () {
      final e = resolve(ev(const NowAnchor([Delta(1, TimeUnit.hour)])), now);
      expect(e.start, DateTime(2026, 3, 10, 10, 0));
      expect(e.isAllDay, isFalse);
    });
    test('day+hour carries past midnight (09:00 + 25h)', () {
      final e = resolve(
        ev(const NowAnchor([Delta(1, TimeUnit.day), Delta(1, TimeUnit.hour)])),
        now,
      );
      expect(e.start, DateTime(2026, 3, 11, 10, 0));
    });
  });

  group('absolute date + year inference', () {
    test('explicit year, no flag', () {
      final e = resolve(
        const DewbeadAst(
          type: DewbeadType.todo,
          when: AbsoluteDate(year: 2026, month: 3, day: 15),
          title: '제출',
        ),
        now,
      );
      expect(e.end, DateTime(2026, 3, 15));
      expect(e.start, isNull);
      expect(e.isAllDay, isTrue);
      expect(e.review, isEmpty);
    });
    test('MM-DD future stays this year + inferredDate', () {
      final e = resolve(
        const DewbeadAst(
          type: DewbeadType.todo,
          when: AbsoluteDate(month: 3, day: 15),
          title: '제출',
        ),
        now,
      );
      expect(e.end, DateTime(2026, 3, 15));
      expect(e.review, contains(ReviewFlag.inferredDate));
    });
    test('MM-DD past rolls to next year', () {
      final e = resolve(
        const DewbeadAst(
          type: DewbeadType.todo,
          when: AbsoluteDate(month: 3, day: 5),
          title: '제출',
        ),
        now,
      );
      expect(e.end, DateTime(2027, 3, 5));
      expect(e.review, contains(ReviewFlag.inferredDate));
    });
  });

  group('endpoints', () {
    test('duration', () {
      final e = resolve(
        ev(
          const TodayAnchor(
            offset: 1,
            offsetUnit: DateUnit.day,
            clock: Clock(15, 0),
          ),
          end: const DurationEndpoint([Delta(85, TimeUnit.minute)]),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 3, 11, 15, 0));
      expect(e.end, DateTime(2026, 3, 11, 16, 25));
    });
    test('(a) clock endpoint crossing midnight rolls +1 day', () {
      final e = resolve(
        ev(
          const TodayAnchor(
            offset: 1,
            offsetUnit: DateUnit.day,
            clock: Clock(22, 0),
          ),
          end: const ClockEndpoint(Clock(2, 0)),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 3, 11, 22, 0));
      expect(e.end, DateTime(2026, 3, 12, 2, 0));
    });
    test('(b) clock endpoint not crossing midnight stays same day', () {
      final e = resolve(
        ev(
          const TodayAnchor(
            offset: 1,
            offsetUnit: DateUnit.day,
            clock: Clock(14, 0),
          ),
          end: const ClockEndpoint(Clock(16, 0)),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 3, 11, 14, 0));
      expect(e.end, DateTime(2026, 3, 11, 16, 0));
    });
    test('(c) absolute endpoint infers year from start, not now', () {
      final e = resolve(
        ev(
          const AbsoluteDate(
            year: 2026,
            month: 12,
            day: 30,
            clock: Clock(9, 0),
          ),
          end: const AbsoluteEndpoint(
            AbsoluteDate(month: 1, day: 2, clock: Clock(18, 0)),
          ),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 12, 30, 9, 0));
      expect(e.end, DateTime(2027, 1, 2, 18, 0));
    });
    test('all-day start with a clock endpoint keeps isAllDay from start', () {
      final e = resolve(
        ev(const TodayAnchor(), end: const ClockEndpoint(Clock(16, 0))),
        now,
      );
      expect(e.isAllDay, isTrue);
      expect(e.start, DateTime(2026, 3, 10));
      expect(e.end, DateTime(2026, 3, 10, 16, 0));
    });
  });

  group('review flags', () {
    test('empty title -> partialInfo', () {
      final e = resolve(
        ev(const TodayAnchor(offset: 1, offsetUnit: DateUnit.day), title: ''),
        now,
      );
      expect(e.review, contains(ReviewFlag.partialInfo));
    });
    test('inferredTitle set when title absent from sourceText', () {
      final e = resolve(
        ev(const TodayAnchor(offset: 1, offsetUnit: DateUnit.day), title: '미팅'),
        now,
        sourceText: '내일 회의 잡아줘',
      );
      expect(e.review, contains(ReviewFlag.inferredTitle));
    });
    test('inferredTitle NOT set when normalized title is a substring', () {
      final e = resolve(
        ev(
          const TodayAnchor(offset: 1, offsetUnit: DateUnit.day),
          title: '갈매기',
        ),
        now,
        sourceText: '공연명: 갈매기 보러가자',
      );
      expect(e.review, isNot(contains(ReviewFlag.inferredTitle)));
    });
    test('inferredTitle held when sourceText omitted', () {
      final e = resolve(
        ev(const TodayAnchor(offset: 1, offsetUnit: DateUnit.day), title: '미팅'),
        now,
      );
      expect(e.review, isNot(contains(ReviewFlag.inferredTitle)));
    });
  });

  group('review flag combinations', () {
    test('inferredDate and inferredTitle together on a todo', () {
      final e = resolve(
        const DewbeadAst(
          type: DewbeadType.todo,
          when: AbsoluteDate(month: 3, day: 5),
          title: '미팅',
        ),
        now,
        sourceText: '3월 5일 회의',
      );
      expect(
        e.review,
        containsAll(<ReviewFlag>[
          ReviewFlag.inferredDate,
          ReviewFlag.inferredTitle,
        ]),
      );
    });

    test('inferredDate fires for an event too (not only todo)', () {
      final e = resolve(
        const DewbeadAst(
          type: DewbeadType.event,
          when: AbsoluteDate(month: 3, day: 15),
          title: '행사',
        ),
        now,
      );
      expect(e.start, DateTime(2026, 3, 15));
      expect(e.review, contains(ReviewFlag.inferredDate));
    });
  });

  group('none', () {
    test('none yields empty event', () {
      final e = resolve(const DewbeadAst(type: DewbeadType.none), now);
      expect(e.type, DewbeadType.none);
      expect(e.start, isNull);
      expect(e.end, isNull);
      expect(e.review, isEmpty);
    });
  });
}
