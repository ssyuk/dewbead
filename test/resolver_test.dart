import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 3, 10, 9, 0); // Tuesday, local

  DewbeadAst ev(Datetime when, {EndpointSpec? end, String title = 'x'}) =>
      DewbeadAst(
        type: DewbeadType.event,
        when: when,
        endpoint: end,
        title: title,
      );

  group('today anchor (t)', () {
    test('t+1 + clock', () {
      final e = resolve(
        ev(const Datetime(date: TodayDate(1), time: ClockTime(15, 0))),
        now,
      );
      expect(e.start, DateTime(2026, 3, 11, 15, 0));
      expect(e.isAllDay, isFalse);
    });
    test('bare t is all-day today', () {
      final e = resolve(ev(const Datetime(date: TodayDate(0))), now);
      expect(e.start, DateTime(2026, 3, 10));
      expect(e.isAllDay, isTrue);
    });
    test('t+3 all-day', () {
      final e = resolve(ev(const Datetime(date: TodayDate(3))), now);
      expect(e.start, DateTime(2026, 3, 13));
      expect(e.isAllDay, isTrue);
    });
  });

  group('week anchor (w)', () {
    test('this week Friday (Monday start)', () {
      final e = resolve(
        ev(
          const Datetime(
            date: WeekDate(0, Weekday.fri),
            time: ClockTime(19, 0),
          ),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 3, 13, 19, 0));
    });
    test('w+3.thu all-day', () {
      final e = resolve(
        ev(const Datetime(date: WeekDate(3, Weekday.thu))),
        now,
      );
      expect(e.start, DateTime(2026, 4, 2));
      expect(e.isAllDay, isTrue);
    });
    test('w+1.mon', () {
      final e = resolve(
        ev(const Datetime(date: WeekDate(1, Weekday.mon))),
        now,
      );
      expect(e.start, DateTime(2026, 3, 16));
    });
    test('past weekday (w.mon while Tue) computed as-is, no correction', () {
      final e = resolve(
        ev(const Datetime(date: WeekDate(0, Weekday.mon))),
        now,
      );
      expect(e.start, DateTime(2026, 3, 9));
    });
  });

  group('month anchor (mo)', () {
    test('this month 17th, all-day', () {
      final e = resolve(ev(const Datetime(date: MonthDate(0, 17))), now);
      expect(e.start, DateTime(2026, 3, 17));
      expect(e.isAllDay, isTrue);
    });
    test('mo+1.17 -> next month', () {
      final e = resolve(ev(const Datetime(date: MonthDate(1, 17))), now);
      expect(e.start, DateTime(2026, 4, 17));
    });
    test('this month 5th in the past stays (no correction)', () {
      final e = resolve(ev(const Datetime(date: MonthDate(0, 5))), now);
      expect(e.start, DateTime(2026, 3, 5));
      expect(e.review, isEmpty);
    });
    test('month-end clamp sets inferredDate (mo+1.31 in April -> 04-30)', () {
      final e = resolve(ev(const Datetime(date: MonthDate(1, 31))), now);
      expect(e.start, DateTime(2026, 4, 30));
      expect(e.review, contains(ReviewFlag.inferredDate));
    });
    test(
      'year carry across December (mo+10.15 from March -> Jan next year)',
      () {
        final e = resolve(ev(const Datetime(date: MonthDate(10, 15))), now);
        expect(e.start, DateTime(2027, 1, 15));
      },
    );
    test('mo-1.15 from January carries back to December of prior year', () {
      final e = resolve(
        ev(const Datetime(date: MonthDate(-1, 15))),
        DateTime(2026, 1, 10), // January NOW: -1 month -> Dec 2025
      );
      expect(e.start, DateTime(2025, 12, 15));
      expect(e.isAllDay, isTrue);
    });
  });

  // Documented limitation (README): an absolute date whose day is invalid for
  // its month is NOT rejected — it rolls over via DateTime normalization,
  // UNLIKE the `mo` anchor which clamps to month-end. These tests pin that.
  group('absolute invalid day-of-month rolls over (not clamped)', () {
    test('explicit-year 2026-04-31 normalizes to 2026-05-01, no flag', () {
      final e = resolve(
        const DewbeadAst(
          type: DewbeadType.event,
          when: Datetime(date: AbsoluteDate(year: 2026, month: 4, day: 31)),
          title: 'x',
        ),
        now,
      );
      expect(
        e.start,
        DateTime(2026, 5, 1),
      ); // Apr 31 -> May 1, not clamped to Apr 30
      expect(e.review, isEmpty); // explicit year -> no inferredDate
    });
    test('MM-DD 02-30 normalizes (Feb 30 -> Mar 2) then year-infers forward', () {
      final e = resolve(
        const DewbeadAst(
          type: DewbeadType.todo,
          when: Datetime(date: AbsoluteDate(month: 2, day: 30)),
          title: 'x',
        ),
        now,
      );
      // Feb 30 2026 -> Mar 2 2026 via normalization; Mar 2 is before NOW (Mar 10)
      // so MM-DD year inference rolls it to 2027. inferredDate is set.
      expect(e.end, DateTime(2027, 3, 2));
      expect(e.review, contains(ReviewFlag.inferredDate));
    });
  });

  group('relative time (n)', () {
    test('n+1h is from-now', () {
      final e = resolve(
        ev(
          const Datetime(
            date: TodayDate(0),
            time: RelativeTime([Delta(1, TimeUnit.hour)]),
          ),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 3, 10, 10, 0));
      expect(e.isAllDay, isFalse);
    });
    test('n+1d1h carries past midnight', () {
      final e = resolve(
        ev(
          const Datetime(
            date: TodayDate(0),
            time: RelativeTime([
              Delta(1, TimeUnit.day),
              Delta(1, TimeUnit.hour),
            ]),
          ),
        ),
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
          when: Datetime(date: AbsoluteDate(year: 2026, month: 3, day: 15)),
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
          when: Datetime(date: AbsoluteDate(month: 3, day: 15)),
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
          when: Datetime(date: AbsoluteDate(month: 3, day: 5)),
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
          const Datetime(date: TodayDate(1), time: ClockTime(15, 0)),
          end: const DurationEndpoint([Delta(85, TimeUnit.minute)]),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 3, 11, 15, 0));
      expect(e.end, DateTime(2026, 3, 11, 16, 25));
    });
    test('datetime endpoint crossing midnight uses explicit date', () {
      final e = resolve(
        ev(
          const Datetime(date: TodayDate(1), time: ClockTime(22, 0)),
          end: const DatetimeEndpoint(
            Datetime(date: TodayDate(2), time: ClockTime(2, 0)),
          ),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 3, 11, 22, 0));
      expect(e.end, DateTime(2026, 3, 12, 2, 0));
    });
    test('datetime endpoint with MM-DD infers year from start, not now', () {
      final e = resolve(
        ev(
          const Datetime(
            date: AbsoluteDate(year: 2026, month: 12, day: 30),
            time: ClockTime(9, 0),
          ),
          end: const DatetimeEndpoint(
            Datetime(
              date: AbsoluteDate(month: 1, day: 2),
              time: ClockTime(18, 0),
            ),
          ),
        ),
        now,
      );
      expect(e.start, DateTime(2026, 12, 30, 9, 0));
      expect(e.end, DateTime(2027, 1, 2, 18, 0));
      expect(e.review, contains(ReviewFlag.inferredDate));
    });
  });

  group('review flags', () {
    test('empty title -> partialInfo', () {
      final e = resolve(ev(const Datetime(date: TodayDate(1)), title: ''), now);
      expect(e.review, contains(ReviewFlag.partialInfo));
    });
    test('inferredTitle set when title absent from sourceText', () {
      final e = resolve(
        ev(const Datetime(date: TodayDate(1)), title: '미팅'),
        now,
        sourceText: '내일 회의 잡아줘',
      );
      expect(e.review, contains(ReviewFlag.inferredTitle));
    });
    test('inferredTitle NOT set when normalized title is a substring', () {
      final e = resolve(
        ev(const Datetime(date: TodayDate(1)), title: '갈매기'),
        now,
        sourceText: '공연명: 갈매기 보러가자',
      );
      expect(e.review, isNot(contains(ReviewFlag.inferredTitle)));
    });
    test('inferredTitle held when sourceText omitted', () {
      final e = resolve(
        ev(const Datetime(date: TodayDate(1)), title: '미팅'),
        now,
      );
      expect(e.review, isNot(contains(ReviewFlag.inferredTitle)));
    });
    test('inferredDate + inferredTitle together on a todo', () {
      final e = resolve(
        const DewbeadAst(
          type: DewbeadType.todo,
          when: Datetime(date: AbsoluteDate(month: 3, day: 5)),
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
  });

  group('todo routing', () {
    test('todo deadline routed to end, start null', () {
      final e = resolve(
        const DewbeadAst(
          type: DewbeadType.todo,
          when: Datetime(date: MonthDate(1, 17)),
          title: '정기검진',
        ),
        now,
      );
      expect(e.start, isNull);
      expect(e.end, DateTime(2026, 4, 17));
      expect(e.isAllDay, isTrue);
    });
  });
}
