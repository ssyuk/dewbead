import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  test('ClockTime equality', () {
    expect(const ClockTime(15, 0), equals(const ClockTime(15, 0)));
    expect(const ClockTime(15, 0), isNot(equals(const ClockTime(15, 1))));
  });

  test('Delta equality', () {
    expect(
      const Delta(85, TimeUnit.minute),
      equals(const Delta(85, TimeUnit.minute)),
    );
    expect(
      const Delta(1, TimeUnit.day),
      isNot(equals(const Delta(1, TimeUnit.hour))),
    );
  });

  test('Datetime holds date_part + optional time_part', () {
    const dt = Datetime(date: TodayDate(1), time: ClockTime(15, 0));
    expect(dt.date, isA<TodayDate>());
    expect((dt.date as TodayDate).offset, 1);
    expect(dt.time, isA<ClockTime>());
  });

  test('DewbeadAst holds datetime + endpoint', () {
    const a = DewbeadAst(
      type: DewbeadType.event,
      when: Datetime(date: TodayDate(1), time: ClockTime(15, 0)),
      endpoint: DurationEndpoint([Delta(1, TimeUnit.hour)]),
      title: '회의',
    );
    expect(a.type, DewbeadType.event);
    expect(a.when.date, isA<TodayDate>());
    expect(a.endpoint, isA<DurationEndpoint>());
  });

  test('WeekDate / MonthDate / AbsoluteDate / RelativeTime construct', () {
    const w = WeekDate(1, Weekday.mon);
    const mo = MonthDate(-1, 5);
    const abs = AbsoluteDate(year: 2026, month: 3, day: 15);
    const rel = RelativeTime([Delta(1, TimeUnit.hour)]);
    expect(w.offset, 1);
    expect(w.weekday, Weekday.mon);
    expect(mo.offset, -1);
    expect(mo.dom, 5);
    expect(abs.year, 2026);
    expect(rel.deltas.single, const Delta(1, TimeUnit.hour));
  });

  test('TodayDate equality', () {
    expect(const TodayDate(0), equals(const TodayDate(0)));
    expect(const TodayDate(0), isNot(equals(const TodayDate(1))));
  });

  test('WeekDate equality', () {
    expect(
      const WeekDate(1, Weekday.mon),
      equals(const WeekDate(1, Weekday.mon)),
    );
    expect(
      const WeekDate(1, Weekday.mon),
      isNot(equals(const WeekDate(1, Weekday.fri))),
    );
    expect(
      const WeekDate(1, Weekday.mon),
      isNot(equals(const WeekDate(2, Weekday.mon))),
    );
  });

  test('MonthDate equality', () {
    expect(const MonthDate(1, 5), equals(const MonthDate(1, 5)));
    expect(const MonthDate(1, 5), isNot(equals(const MonthDate(1, 6))));
    expect(const MonthDate(1, 5), isNot(equals(const MonthDate(2, 5))));
  });

  test('AbsoluteDate equality', () {
    expect(
      const AbsoluteDate(year: 2026, month: 3, day: 15),
      equals(const AbsoluteDate(year: 2026, month: 3, day: 15)),
    );
    expect(
      const AbsoluteDate(month: 3, day: 15),
      isNot(equals(const AbsoluteDate(year: 2026, month: 3, day: 15))),
    );
    expect(
      const AbsoluteDate(year: 2026, month: 3, day: 15),
      isNot(equals(const AbsoluteDate(year: 2026, month: 3, day: 16))),
    );
  });

  test('Datetime equality (date + optional time)', () {
    expect(
      const Datetime(date: TodayDate(1), time: ClockTime(15, 0)),
      equals(const Datetime(date: TodayDate(1), time: ClockTime(15, 0))),
    );
    expect(
      const Datetime(date: TodayDate(1)),
      isNot(equals(const Datetime(date: TodayDate(1), time: ClockTime(15, 0)))),
    );
    expect(
      const Datetime(date: TodayDate(1), time: ClockTime(15, 0)),
      isNot(equals(const Datetime(date: TodayDate(2), time: ClockTime(15, 0)))),
    );
  });

  test('RelativeTime equality (element-wise)', () {
    expect(
      const RelativeTime([Delta(1, TimeUnit.day), Delta(1, TimeUnit.hour)]),
      equals(
        const RelativeTime([Delta(1, TimeUnit.day), Delta(1, TimeUnit.hour)]),
      ),
    );
    expect(
      const RelativeTime([Delta(1, TimeUnit.hour)]),
      isNot(equals(const RelativeTime([Delta(2, TimeUnit.hour)]))),
    );
    expect(
      const RelativeTime([Delta(1, TimeUnit.hour)]),
      isNot(
        equals(
          const RelativeTime([Delta(1, TimeUnit.hour), Delta(1, TimeUnit.day)]),
        ),
      ),
    );
  });

  test('DurationEndpoint equality (element-wise)', () {
    expect(
      const DurationEndpoint([Delta(90, TimeUnit.minute)]),
      equals(const DurationEndpoint([Delta(90, TimeUnit.minute)])),
    );
    expect(
      const DurationEndpoint([Delta(90, TimeUnit.minute)]),
      isNot(equals(const DurationEndpoint([Delta(1, TimeUnit.hour)]))),
    );
  });

  test('DatetimeEndpoint equality', () {
    expect(
      const DatetimeEndpoint(
        Datetime(date: TodayDate(2), time: ClockTime(2, 0)),
      ),
      equals(
        const DatetimeEndpoint(
          Datetime(date: TodayDate(2), time: ClockTime(2, 0)),
        ),
      ),
    );
    expect(
      const DatetimeEndpoint(
        Datetime(date: TodayDate(2), time: ClockTime(2, 0)),
      ),
      isNot(
        equals(
          const DatetimeEndpoint(
            Datetime(date: TodayDate(3), time: ClockTime(2, 0)),
          ),
        ),
      ),
    );
  });
}
