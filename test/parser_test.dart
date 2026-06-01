import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  // Parse a single-record document and return its sole AST.
  DewbeadAst ast(String s) {
    final r = parse(s);
    expect(
      r.errors,
      isEmpty,
      reason: 'unexpected errors for "$s": ${r.errors}',
    );
    expect(r.asts, hasLength(1), reason: 'expected 1 ast for "$s": ${r.asts}');
    return r.asts.single;
  }

  // Parse a single-record document expected to fail; return its error reason.
  ParseError err(String s) {
    final r = parse(s);
    expect(r.errors, hasLength(1), reason: 'expected 1 error for "$s": $r');
    return r.errors.single.reason;
  }

  group('document split', () {
    test('N -> empty asts and errors', () {
      final r = parse('N');
      expect(r.asts, isEmpty);
      expect(r.errors, isEmpty);
    });
    test('empty -> empty asts and errors (not an error)', () {
      final r = parse('   ');
      expect(r.asts, isEmpty);
      expect(r.errors, isEmpty);
    });
    test('trailing and consecutive ;; segments are skipped, not errors', () {
      expect(parse('Et+1/15:00>회의;;').errors, isEmpty);
      expect(parse(';;Et+1/15:00>회의').errors, isEmpty);
      final r = parse('Et+1/15:00>a;;;;Tmo.5>b');
      expect(r.asts, hasLength(2));
      expect(r.errors, isEmpty);
    });
    test('two records via ;;', () {
      final r = parse('Et+1/15:00>회의;;Tw.fri>보고서');
      expect(r.errors, isEmpty);
      expect(r.asts, hasLength(2));
      expect(r.asts[0].type, DewbeadType.event);
      expect(r.asts[1].type, DewbeadType.todo);
    });
    test('partial failure keeps the good record, collects the bad', () {
      final r = parse('Et+1/15:00>회의;;쓰레기');
      expect(r.asts, hasLength(1));
      expect(r.asts.single.title, '회의');
      expect(r.errors.single.rawInput, '쓰레기');
      expect(r.errors.single.reason, ParseError.notADewbead);
    });
    test('segment "N" inside a multi-record is invalid', () {
      final r = parse('Et+1/15:00>회의;;N');
      expect(r.asts, hasLength(1));
      expect(r.errors.single.reason, ParseError.notADewbead);
    });
    test('segments are trimmed', () {
      final r = parse('Et+1/15:00>회의 ;; Tw.fri>보고서');
      expect(r.errors, isEmpty);
      expect(r.asts, hasLength(2));
    });
  });

  group('type & markers', () {
    test('event + title after first >', () {
      final a = ast('Et+1>회의');
      expect(a.type, DewbeadType.event);
      expect(a.title, '회의');
    });
    test('todo type', () => expect(ast('T03-15>제출').type, DewbeadType.todo));
    test('title keeps > @ ~ : / after first >', () {
      expect(ast('Et+1>a > b @ c ~ d : e / f').title, 'a > b @ c ~ d : e / f');
    });
    test('empty title allowed', () => expect(ast('Ew+1.mon>').title, ''));
    test('location split on @', () {
      final a = ast('Ew.fri/19:00~+85m@소극장>공연');
      expect(a.location, '소극장');
      expect(a.title, '공연');
    });
    test('empty location (@>) normalizes to null', () {
      expect(ast('Et+1@>회의').location, isNull);
    });
  });

  group('today anchor (t)', () {
    test('bare t is offset 0, all-day', () {
      final a = ast('Et>x');
      expect(a.when.date, const TodayDate(0));
      expect(a.when.time, isNull);
    });
    test('t+1 with clock', () {
      final a = ast('Et+1/15:00>x');
      expect(a.when.date, const TodayDate(1));
      expect(a.when.time, const ClockTime(15, 0));
    });
    test('negative offset', () {
      expect(ast('Et-2>x').when.date, const TodayDate(-2));
    });
  });

  group('week anchor (w)', () {
    test('w.fri no offset', () {
      expect(ast('Ew.fri>x').when.date, const WeekDate(0, Weekday.fri));
    });
    test('w+1.mon', () {
      expect(ast('Ew+1.mon>x').when.date, const WeekDate(1, Weekday.mon));
    });
    test('w without weekday is malformed', () {
      expect(err('Ew>x'), ParseError.malformedDatetime);
      expect(err('Ew+1>x'), ParseError.malformedDatetime);
    });
    test('w with a day number (w.17) is malformed', () {
      expect(err('Ew.17>x'), ParseError.malformedDatetime);
    });
  });

  group('month anchor (mo)', () {
    test('mo.17 no offset', () {
      expect(ast('Tmo.17>x').when.date, const MonthDate(0, 17));
    });
    test('mo+1.5 / mo-1.5', () {
      expect(ast('Tmo+1.5>x').when.date, const MonthDate(1, 5));
      expect(ast('Tmo-1.5>x').when.date, const MonthDate(-1, 5));
    });
    test('mo without a day is malformed', () {
      expect(err('Tmo>x'), ParseError.malformedDatetime);
      expect(err('Tmo+1>x'), ParseError.malformedDatetime);
    });
    test('mo with a weekday (mo.fri) is malformed', () {
      expect(err('Tmo.fri>x'), ParseError.malformedDatetime);
    });
    test('day out of range is invalidDate', () {
      expect(err('Tmo.40>x'), ParseError.invalidDate);
    });
  });

  group('absolute date', () {
    test('full date with year', () {
      expect(
        ast('T2026-03-15>x').when.date,
        const AbsoluteDate(year: 2026, month: 3, day: 15),
      );
    });
    test('MM-DD no year', () {
      expect(ast('T03-15>x').when.date, const AbsoluteDate(month: 3, day: 15));
    });
    test('absolute with /clock', () {
      final a = ast('E2026-03-15/09:00>x');
      expect(a.when.date, const AbsoluteDate(year: 2026, month: 3, day: 15));
      expect(a.when.time, const ClockTime(9, 0));
    });
    test('invalid date', () => expect(err('T13-40>x'), ParseError.invalidDate));
  });

  group('time_part', () {
    test('relative n on t0', () {
      final a = ast('Et/n+1h>x');
      expect(a.when.date, const TodayDate(0));
      expect(a.when.time, const RelativeTime([Delta(1, TimeUnit.hour)]));
    });
    test('chained relative deltas', () {
      expect((ast('Et/n+1d1h>x').when.time as RelativeTime).deltas, const [
        Delta(1, TimeUnit.day),
        Delta(1, TimeUnit.hour),
      ]);
    });
    test('relative n on a non-zero t offset is malformed (t+3/n+1h)', () {
      expect(err('Et+3/n+1h>x'), ParseError.malformedDatetime);
    });
    test('relative n on a non-t anchor is malformed', () {
      expect(err('Ew.fri/n+1h>x'), ParseError.malformedDatetime);
    });
    test('invalid clock', () {
      expect(err('Et+1/25:00>x'), ParseError.invalidClock);
    });
    test('clock boundaries 00:00 and 23:59 are valid', () {
      expect(ast('Et+1/00:00>x').when.time, const ClockTime(0, 0));
      expect(ast('Et+1/23:59>x').when.time, const ClockTime(23, 59));
    });
    test('garbage time_part is malformed', () {
      expect(err('Et+1/zz>x'), ParseError.malformedDatetime);
    });
    test('extra slash is malformed', () {
      expect(err('Et+1/15:00/x>x'), ParseError.malformedDatetime);
    });
  });

  group('endpoints', () {
    test('duration', () {
      final e = ast('Et+1/15:00~+85m>x').endpoint;
      expect(e, isA<DurationEndpoint>());
      expect((e as DurationEndpoint).deltas, const [
        Delta(85, TimeUnit.minute),
      ]);
    });
    test('duration with multiple deltas', () {
      final e = ast('Et+1/15:00~+1h30m>x').endpoint;
      expect((e as DurationEndpoint).deltas, const [
        Delta(1, TimeUnit.hour),
        Delta(30, TimeUnit.minute),
      ]);
    });
    test('negative duration', () {
      final e = ast('Et+1/15:00~-30m>x').endpoint;
      expect((e as DurationEndpoint).deltas, const [
        Delta(-30, TimeUnit.minute),
      ]);
    });
    test('datetime endpoint with a week anchor', () {
      final e = ast('Et+1/22:00~w.fri/10:00>x').endpoint;
      final dt = (e as DatetimeEndpoint).datetime;
      expect(dt.date, const WeekDate(0, Weekday.fri));
      expect(dt.time, const ClockTime(10, 0));
    });
    test('datetime endpoint (cross-midnight, date explicit)', () {
      final e = ast('Et+1/22:00~t+2/02:00>x').endpoint;
      expect(e, isA<DatetimeEndpoint>());
      final dt = (e as DatetimeEndpoint).datetime;
      expect(dt.date, const TodayDate(2));
      expect(dt.time, const ClockTime(2, 0));
    });
    test('no endpoint', () => expect(ast('Et+1/15:00>x').endpoint, isNull));
    test('todo with ~ is rejected', () {
      expect(err('T03-15~+1h>x'), ParseError.todoWithEndpoint);
    });
    test('multiple ~ rejected', () {
      expect(err('Et+1/14:00~+1h~+2h>x'), ParseError.multipleEndpoints);
    });
    test('malformed endpoint', () {
      expect(err('Et+1/14:00~zzz>x'), ParseError.malformedEndpoint);
    });
  });

  group('errors', () {
    test('not a dewbead', () => expect(err('X foo>x'), ParseError.notADewbead));
    test('missing >', () => expect(err('Et+1'), ParseError.missingTitleMarker));
    test('over-long numeric offset is graceful (no throw)', () {
      expect(
        err('Et+99999999999999999999999999999999>x'),
        ParseError.malformedDatetime,
      );
    });
  });
}
