import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  DewbeadAst ast(String s) {
    final r = parse(s);
    expect(r, isA<Ok<DewbeadAst>>(), reason: 'expected Ok for "$s" but got $r');
    return (r as Ok<DewbeadAst>).value;
  }

  ParseError err(String s) {
    final r = parse(s);
    expect(
      r,
      isA<Err<DewbeadAst>>(),
      reason: 'expected Err for "$s" but got $r',
    );
    return (r as Err<DewbeadAst>).reason;
  }

  group('type & markers', () {
    test('N -> none', () {
      final a = ast('N');
      expect(a.type, DewbeadType.none);
      expect(a.when, isNull);
      expect(a.title, isNull);
    });
    test('event + title after first >', () {
      final a = ast('Et+1d>회의');
      expect(a.type, DewbeadType.event);
      expect(a.title, '회의');
    });
    test('todo type', () => expect(ast('T03-15>제출').type, DewbeadType.todo));
    test('title keeps > @ ~ : after first >', () {
      expect(ast('Et+1d>a > b @ c ~ d : e').title, 'a > b @ c ~ d : e');
    });
    test('empty title allowed', () => expect(ast('Et+1w.mon>').title, ''));
    test('location split on @', () {
      final a = ast('Et.fri19:00~+85m@소극장>공연');
      expect(a.location, '소극장');
      expect(a.title, '공연');
    });
  });

  group('errors', () {
    test('empty', () => expect(err('   '), ParseError.empty));
    test('not a dewbead', () => expect(err('X foo'), ParseError.notADewbead));
    test('N with junk', () => expect(err('N광고'), ParseError.notADewbead));
    test(
      'missing >',
      () => expect(err('Et+1d'), ParseError.missingTitleMarker),
    );
    test(
      'todo with ~',
      () => expect(err('T03-15~16:00>x'), ParseError.todoWithEndpoint),
    );
    test(
      'multiple ~',
      () =>
          expect(err('Et+1d14:00~16:00~18:00>x'), ParseError.multipleEndpoints),
    );
    test(
      't with h unit malformed',
      () => expect(err('Et+1h>x'), ParseError.malformedDatetime),
    );
    test(
      'now junk',
      () => expect(err('En+1x>x'), ParseError.malformedDatetime),
    );
    test(
      'invalid clock',
      () => expect(err('Et+1d25:00>x'), ParseError.invalidClock),
    );
    test('invalid date', () => expect(err('T13-40>x'), ParseError.invalidDate));
    test(
      'malformed endpoint',
      () => expect(err('Et+1d14:00~zzz>x'), ParseError.malformedEndpoint),
    );
    test('over-long numeric offset is graceful (no throw)', () {
      expect(
        err('Et+99999999999999999999999999999999d>x'),
        ParseError.malformedDatetime,
      );
    });
  });

  group('today anchor', () {
    test('offset days + clock', () {
      final a = ast('Et+1d15:00>x').when as TodayAnchor;
      expect(a.offset, 1);
      expect(a.offsetUnit, DateUnit.day);
      expect(a.weekday, isNull);
      expect(a.clock, const Clock(15, 0));
    });
    test('weekday + clock', () {
      final a = ast('Et.fri19:00>x').when as TodayAnchor;
      expect(a.offset, isNull);
      expect(a.weekday, Weekday.fri);
      expect(a.clock, const Clock(19, 0));
    });
    test('week offset + weekday, all-day token', () {
      final a = ast('Et+3w.thu>x').when as TodayAnchor;
      expect(a.offset, 3);
      expect(a.offsetUnit, DateUnit.week);
      expect(a.weekday, Weekday.thu);
      expect(a.clock, isNull);
    });
    test('negative offset', () {
      final a = ast('Et-2d>x').when as TodayAnchor;
      expect(a.offset, -2);
      expect(a.offsetUnit, DateUnit.day);
    });
    test('bare t is a valid all-day today anchor', () {
      final a = parse('Et>x');
      expect(a, isA<Ok<DewbeadAst>>());
      final t = (a as Ok<DewbeadAst>).value.when as TodayAnchor;
      expect(t.offset, isNull);
      expect(t.offsetUnit, isNull);
      expect(t.weekday, isNull);
      expect(t.clock, isNull);
    });
  });

  group('now anchor', () {
    test('single delta', () {
      expect((ast('En+1h>x').when as NowAnchor).deltas, [
        const Delta(1, TimeUnit.hour),
      ]);
    });
    test('chained deltas', () {
      expect((ast('En+1d1h>x').when as NowAnchor).deltas, [
        const Delta(1, TimeUnit.day),
        const Delta(1, TimeUnit.hour),
      ]);
    });
    test('minutes', () {
      expect((ast('En+30m>x').when as NowAnchor).deltas, [
        const Delta(30, TimeUnit.minute),
      ]);
    });
    test('bare n with no deltas is malformed', () {
      final r = parse('En>x');
      expect(r, isA<Err<DewbeadAst>>());
      expect((r as Err<DewbeadAst>).reason, ParseError.malformedDatetime);
    });
  });

  group('absolute date', () {
    test('full date with year, no clock', () {
      final a = ast('T2026-03-15>x').when as AbsoluteDate;
      expect(a.year, 2026);
      expect(a.month, 3);
      expect(a.day, 15);
      expect(a.clock, isNull);
    });
    test('MM-DD no year', () {
      final a = ast('T03-15>x').when as AbsoluteDate;
      expect(a.year, isNull);
      expect(a.month, 3);
      expect(a.day, 15);
    });
    test('absolute with space + clock', () {
      final a = ast('E2026-03-15 09:00>x').when as AbsoluteDate;
      expect(a.year, 2026);
      expect(a.clock, const Clock(9, 0));
    });
  });

  group('endpoints', () {
    test('duration', () {
      final e = ast('Et+1d15:00~+85m>x').endpoint;
      expect(e, isA<DurationEndpoint>());
      expect((e as DurationEndpoint).deltas, [
        const Delta(85, TimeUnit.minute),
      ]);
    });
    test('clock only', () {
      final e = ast('Et+1d14:00~16:00>x').endpoint;
      expect(e, isA<ClockEndpoint>());
      expect((e as ClockEndpoint).clock, const Clock(16, 0));
    });
    test('absolute endpoint, year omitted', () {
      final e = ast('E2026-12-30 09:00~01-02 18:00>x').endpoint;
      expect(e, isA<AbsoluteEndpoint>());
      final d = (e as AbsoluteEndpoint).date;
      expect(d.year, isNull);
      expect(d.month, 1);
      expect(d.day, 2);
      expect(d.clock, const Clock(18, 0));
    });
    test('no endpoint', () => expect(ast('Et+1d15:00>x').endpoint, isNull));
  });
}
