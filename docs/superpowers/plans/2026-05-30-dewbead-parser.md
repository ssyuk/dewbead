# dewbead Parser Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a pure-Dart library that parses `dewdrop` output lines (dewbead) into structured `ParsedEvent` objects, with NOW isolated into a second stage.

**Architecture:** Two stages enforce spec §1/§7 ("the model never knows NOW"). `parse(String) → AstResult` is pure syntax (no NOW). `resolve(DewbeadAst, DateTime now, {String? sourceText}) → ParsedEvent` does all NOW-based work (weekday/week math, carry, year inference, endpoint computation, review-flag assembly). `parseDewbead(...)` chains both. Times are naive local `DateTime`s (never UTC → `toIso8601String()` never emits `Z`). Parsing never throws — failures return `Err(reason, rawInput)`.

**Tech Stack:** Dart 3.12 (sealed classes, records, pattern matching), `dart:core` only (no runtime deps), `package:test`, `package:lints`.

**Reference spec:** `dewbead-v1.md` (single source of truth). **Design:** `docs/superpowers/specs/2026-05-30-dewbead-parser-design.md`.

**Conventions for every commit in this plan:** work happens on branch `feature/dewbead-parser`; every commit message ends with the trailer:
```
Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>
```

**Fixed test NOW:** `DateTime(2026, 3, 10, 9, 0)` — Tuesday, local. (Built with the local `DateTime(...)` constructor so equality checks are machine-timezone independent.)

---

## File Structure

| File | Responsibility |
|---|---|
| `lib/dewbead.dart` | Barrel — public exports + library dartdoc |
| `lib/src/types.dart` | `DewbeadType`, `ReviewFlag`, `ParseError`, `ParsedEvent`, `Result/Ok/Err`, `ParseResult` |
| `lib/src/ast.dart` | `DewbeadAst` + `DateSpec`/`EndpointSpec` hierarchies + `Clock`/`Delta` + `DateUnit`/`TimeUnit`/`Weekday` + `AstResult` |
| `lib/src/parser.dart` | `parse()` — stage 1 (NOW-free) |
| `lib/src/resolver.dart` | `resolve()` — stage 2 (NOW-based) + private normalization helper |
| `lib/src/facade.dart` | `parseDewbead()` — combined pipeline |
| `test/types_test.dart` | Equality of value/result types |
| `test/ast_test.dart` | AST construction + leaf equality |
| `test/parser_test.dart` | Stage 1, tested through `parse()` with **no NOW** |
| `test/resolver_test.dart` | Stage 2 edges via hand-built ASTs + fixed NOW |
| `test/golden_test.dart` | §9 13 examples + midnight regression, end-to-end |
| `test/facade_test.dart` | Combined Ok/Err paths |

Dependency direction (no cycles): `ast.dart → types.dart`; `parser/resolver → types + ast`; `facade → all`.

---

### Task 1: Core types (`types.dart`)

**Files:**
- Create: `lib/src/types.dart`
- Modify: `lib/dewbead.dart` (replace scaffold export)
- Delete: `lib/src/dewbead_base.dart`, `test/dewbead_test.dart`
- Test: `test/types_test.dart`

- [ ] **Step 1: Resolve deps and remove scaffold**

Run:
```bash
dart pub get
git rm -q lib/src/dewbead_base.dart test/dewbead_test.dart
```
Expected: `dart pub get` ends with `Got dependencies!`; `git rm` removes the two scaffold files.

- [ ] **Step 2: Write the failing test** — `test/types_test.dart`

```dart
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

  test('Ok/Err equality', () {
    expect(const Ok<int>(1), equals(const Ok<int>(1)));
    expect(
      const Err<int>(ParseError.empty, 'raw'),
      equals(const Err<int>(ParseError.empty, 'raw')),
    );
    expect(const Ok<int>(1), isNot(equals(const Err<int>(ParseError.empty, ''))));
  });
}
```

- [ ] **Step 3: Update the barrel** — `lib/dewbead.dart`

```dart
/// Parse `dewdrop` output lines (dewbead) into structured calendar events.
///
/// Two stages keep NOW isolated: [parse] (NOW-free syntax) and [resolve]
/// (NOW-based absolutization). [parseDewbead] runs both.
library;

export 'src/types.dart';
```

- [ ] **Step 4: Run test to verify it fails**

Run: `dart test test/types_test.dart`
Expected: FAIL — compile error, `types.dart` / `ParsedEvent` not found.

- [ ] **Step 5: Implement** — `lib/src/types.dart`

```dart
/// What a dewbead line represents.
enum DewbeadType { event, todo, none }

/// Review hints attached to a [ParsedEvent].
///
/// The model-owned flags ([vagueTime], [unclearContext], [multipleCandidates])
/// are reserved for a future protocol extension and are never emitted in v1.
/// Code-owned flags emitted by `resolve`: [partialInfo] (empty title),
/// [inferredDate] (year filled into an `MM-DD`), [inferredTitle] (title absent
/// from the supplied source text).
enum ReviewFlag {
  vagueTime,
  unclearContext,
  multipleCandidates,
  partialInfo,
  inferredDate,
  inferredTitle,
}

/// Why a dewbead string could not be parsed.
enum ParseError {
  empty,
  notADewbead,
  missingTitleMarker,
  malformedDatetime,
  malformedEndpoint,
  invalidClock,
  invalidDate,
  multipleEndpoints,
  todoWithEndpoint,
}

/// A fully resolved calendar item.
///
/// [start]/[end] are naive local [DateTime]s (wall-clock in NOW's zone; never
/// UTC, so `toIso8601String()` never emits `Z`). For [DewbeadType.todo] the
/// deadline is in [end] and [start] is null.
class ParsedEvent {
  final DewbeadType type;
  final String? title;
  final bool isAllDay;
  final DateTime? start;
  final DateTime? end;
  final String? location;
  final Set<ReviewFlag> review;

  const ParsedEvent({
    required this.type,
    this.title,
    this.isAllDay = false,
    this.start,
    this.end,
    this.location,
    this.review = const {},
  });

  @override
  bool operator ==(Object other) =>
      other is ParsedEvent &&
      other.type == type &&
      other.title == title &&
      other.isAllDay == isAllDay &&
      other.start == start &&
      other.end == end &&
      other.location == location &&
      other.review.length == review.length &&
      other.review.containsAll(review);

  @override
  int get hashCode => Object.hash(type, title, isAllDay, start, end, location,
      Object.hashAllUnordered(review));

  @override
  String toString() =>
      'ParsedEvent(type: $type, title: $title, isAllDay: $isAllDay, '
      'start: $start, end: $end, location: $location, review: $review)';
}

/// Result of a parsing operation: [Ok] with a value, or [Err].
sealed class Result<T> {
  const Result();
}

/// Successful result wrapping [value].
final class Ok<T> extends Result<T> {
  final T value;
  const Ok(this.value);

  @override
  bool operator ==(Object other) => other is Ok<T> && other.value == value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => 'Ok($value)';
}

/// Failed result carrying a [reason] and the original [rawInput].
final class Err<T> extends Result<T> {
  final ParseError reason;
  final String rawInput;
  const Err(this.reason, this.rawInput);

  @override
  bool operator ==(Object other) =>
      other is Err<T> && other.reason == reason && other.rawInput == rawInput;
  @override
  int get hashCode => Object.hash(reason, rawInput);
  @override
  String toString() => 'Err($reason, "$rawInput")';
}

/// Result of the combined parse + resolve pipeline.
typedef ParseResult = Result<ParsedEvent>;
```

- [ ] **Step 6: Run test to verify it passes**

Run: `dart test test/types_test.dart`
Expected: PASS — All tests passed!

- [ ] **Step 7: Commit**

```bash
git add lib/dewbead.dart lib/src/types.dart test/types_test.dart
git commit -m "feat: core value and result types" \
  -m "Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 2: AST types (`ast.dart`)

**Files:**
- Create: `lib/src/ast.dart`
- Modify: `lib/dewbead.dart` (add export)
- Test: `test/ast_test.dart`

- [ ] **Step 1: Write the failing test** — `test/ast_test.dart`

```dart
import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  test('Clock equality', () {
    expect(const Clock(15, 0), equals(const Clock(15, 0)));
    expect(const Clock(15, 0), isNot(equals(const Clock(15, 1))));
  });

  test('Delta equality', () {
    expect(const Delta(85, TimeUnit.minute),
        equals(const Delta(85, TimeUnit.minute)));
    expect(const Delta(1, TimeUnit.day),
        isNot(equals(const Delta(1, TimeUnit.hour))));
  });

  test('DewbeadAst holds anchor + endpoint', () {
    const a = DewbeadAst(
      type: DewbeadType.event,
      when: TodayAnchor(offset: 1, offsetUnit: DateUnit.day, clock: Clock(15, 0)),
      endpoint: DurationEndpoint([Delta(1, TimeUnit.hour)]),
      title: '회의',
    );
    expect(a.type, DewbeadType.event);
    expect(a.when, isA<TodayAnchor>());
    expect(a.endpoint, isA<DurationEndpoint>());
  });

  test('AstResult typedef usable', () {
    const AstResult r = Ok(DewbeadAst(type: DewbeadType.none));
    expect(r, isA<Ok<DewbeadAst>>());
  });
}
```

- [ ] **Step 2: Add the export** — `lib/dewbead.dart` (add line below the existing export)

```dart
export 'src/ast.dart';
export 'src/types.dart';
```

- [ ] **Step 3: Run test to verify it fails**

Run: `dart test test/ast_test.dart`
Expected: FAIL — `Clock` / `ast.dart` not found.

- [ ] **Step 4: Implement** — `lib/src/ast.dart`

```dart
import 'types.dart';

/// Unit for a `t` anchor offset.
enum DateUnit { day, week }

/// Unit for an `n` anchor / duration delta.
enum TimeUnit { day, hour, minute }

/// Day of week for `t.WD`. Enum index 0..6 maps to ISO 1..7 (Mon..Sun).
enum Weekday { mon, tue, wed, thu, fri, sat, sun }

/// A 24-hour wall-clock time `hh:mm`.
class Clock {
  final int hour;
  final int minute;
  const Clock(this.hour, this.minute);

  @override
  bool operator ==(Object other) =>
      other is Clock && other.hour == hour && other.minute == minute;
  @override
  int get hashCode => Object.hash(hour, minute);
  @override
  String toString() => 'Clock($hour:$minute)';
}

/// A signed relative amount, e.g. `+85m` → `Delta(85, minute)`.
class Delta {
  final int signedValue;
  final TimeUnit unit;
  const Delta(this.signedValue, this.unit);

  @override
  bool operator ==(Object other) =>
      other is Delta && other.signedValue == signedValue && other.unit == unit;
  @override
  int get hashCode => Object.hash(signedValue, unit);
  @override
  String toString() => 'Delta($signedValue, $unit)';
}

/// The start (or todo deadline) datetime token — NOW-free.
sealed class DateSpec {
  const DateSpec();
}

/// `t [±Nd|±Nw] [.WD] [clock]`.
final class TodayAnchor extends DateSpec {
  final int? offset;
  final DateUnit? offsetUnit;
  final Weekday? weekday;
  final Clock? clock;
  const TodayAnchor({this.offset, this.offsetUnit, this.weekday, this.clock});
}

/// `n {±N(d|h|m)}` — 1+ chained deltas.
final class NowAnchor extends DateSpec {
  final List<Delta> deltas;
  const NowAnchor(this.deltas);
}

/// `(yyyy-)mm-dd [clock]`. [year] null → inferred in resolve.
final class AbsoluteDate extends DateSpec {
  final int? year;
  final int month;
  final int day;
  final Clock? clock;
  const AbsoluteDate({
    this.year,
    required this.month,
    required this.day,
    this.clock,
  });
}

/// The `~` endpoint token (event only) — NOW-free.
sealed class EndpointSpec {
  const EndpointSpec();
}

/// `~+90m` — duration added to start.
final class DurationEndpoint extends EndpointSpec {
  final List<Delta> deltas;
  const DurationEndpoint(this.deltas);
}

/// `~16:00` — clock only; date inherited from start.
final class ClockEndpoint extends EndpointSpec {
  final Clock clock;
  const ClockEndpoint(this.clock);
}

/// `~2026-03-15 18:00` — absolute end datetime.
final class AbsoluteEndpoint extends EndpointSpec {
  final AbsoluteDate date;
  const AbsoluteEndpoint(this.date);
}

/// Pure syntactic parse of one dewbead line (NOW-free).
class DewbeadAst {
  final DewbeadType type;
  final DateSpec? when;
  final EndpointSpec? endpoint;
  final String? location;
  final String? title;
  const DewbeadAst({
    required this.type,
    this.when,
    this.endpoint,
    this.location,
    this.title,
  });
}

/// Result of stage-1 [parse].
typedef AstResult = Result<DewbeadAst>;
```

- [ ] **Step 5: Run test to verify it passes**

Run: `dart test test/ast_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add lib/dewbead.dart lib/src/ast.dart test/ast_test.dart
git commit -m "feat: AST node types for stage-1 parse output" \
  -m "Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 3: Stage-1 parser (`parser.dart`)

Tested entirely through the public `parse()` with **no NOW argument** — this is the proof that stage 1 is NOW-free.

**Files:**
- Create: `lib/src/parser.dart`
- Modify: `lib/dewbead.dart` (add export)
- Test: `test/parser_test.dart`

- [ ] **Step 1: Write the failing test** — `test/parser_test.dart`

```dart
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
    expect(r, isA<Err<DewbeadAst>>(),
        reason: 'expected Err for "$s" but got $r');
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
    test('missing >', () => expect(err('Et+1d'), ParseError.missingTitleMarker));
    test('todo with ~',
        () => expect(err('T03-15~16:00>x'), ParseError.todoWithEndpoint));
    test('multiple ~',
        () => expect(err('Et+1d14:00~16:00~18:00>x'), ParseError.multipleEndpoints));
    test('t with h unit malformed',
        () => expect(err('Et+1h>x'), ParseError.malformedDatetime));
    test('now junk', () => expect(err('En+1x>x'), ParseError.malformedDatetime));
    test('invalid clock', () => expect(err('Et+1d25:00>x'), ParseError.invalidClock));
    test('invalid date', () => expect(err('T13-40>x'), ParseError.invalidDate));
    test('malformed endpoint',
        () => expect(err('Et+1d14:00~zzz>x'), ParseError.malformedEndpoint));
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
  });

  group('now anchor', () {
    test('single delta', () {
      expect((ast('En+1h>x').when as NowAnchor).deltas,
          [const Delta(1, TimeUnit.hour)]);
    });
    test('chained deltas', () {
      expect((ast('En+1d1h>x').when as NowAnchor).deltas,
          [const Delta(1, TimeUnit.day), const Delta(1, TimeUnit.hour)]);
    });
    test('minutes', () {
      expect((ast('En+30m>x').when as NowAnchor).deltas,
          [const Delta(30, TimeUnit.minute)]);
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
      expect((e as DurationEndpoint).deltas, [const Delta(85, TimeUnit.minute)]);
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
```

- [ ] **Step 2: Add the export** — `lib/dewbead.dart` (final form for this task)

```dart
export 'src/ast.dart';
export 'src/parser.dart';
export 'src/types.dart';
```

- [ ] **Step 3: Run test to verify it fails**

Run: `dart test test/parser_test.dart`
Expected: FAIL — `parse` not defined.

- [ ] **Step 4: Implement** — `lib/src/parser.dart`

```dart
import 'ast.dart';
import 'types.dart';

/// Stage 1: parse a dewbead line into a [DewbeadAst] without touching NOW.
///
/// Returns [Ok] with the AST, or [Err] with a [ParseError] and the raw input.
AstResult parse(String dewbead) {
  final s = dewbead.trim();
  if (s.isEmpty) return Err(ParseError.empty, dewbead);

  // 1. type / N
  final first = s[0];
  if (first == 'N') {
    if (s.length != 1) return Err(ParseError.notADewbead, dewbead);
    return const Ok(DewbeadAst(type: DewbeadType.none));
  }
  final DewbeadType type;
  switch (first) {
    case 'E':
      type = DewbeadType.event;
    case 'T':
      type = DewbeadType.todo;
    default:
      return Err(ParseError.notADewbead, dewbead);
  }

  // 2. title at first '>'
  final gt = s.indexOf('>');
  if (gt < 0) return Err(ParseError.missingTitleMarker, dewbead);
  final title = s.substring(gt + 1);
  var meta = s.substring(1, gt);

  // 3. location at first '@'
  String? location;
  final at = meta.indexOf('@');
  if (at >= 0) {
    location = meta.substring(at + 1);
    meta = meta.substring(0, at);
  }

  // 4. when / endpoint split on '~'
  final seg = meta.split('~');
  if (seg.length > 2) return Err(ParseError.multipleEndpoints, dewbead);
  if (seg.length == 2 && type == DewbeadType.todo) {
    return Err(ParseError.todoWithEndpoint, dewbead);
  }

  try {
    final when = _parseDatetime(seg[0]);
    final endpoint = seg.length == 2 ? _parseEndpoint(seg[1]) : null;
    return Ok(DewbeadAst(
      type: type,
      when: when,
      endpoint: endpoint,
      location: location,
      title: title,
    ));
  } on _ParseException catch (e) {
    return Err(e.reason, dewbead);
  }
}

/// Internal control-flow exception carrying a [ParseError].
class _ParseException implements Exception {
  final ParseError reason;
  _ParseException(this.reason);
}

final _todayRe = RegExp(
  r'^t'
  r'(?:([+-]\d+)([dw]))?'
  r'(?:\.(mon|tue|wed|thu|fri|sat|sun))?'
  r'(?:(\d{1,2}):(\d{2}))?$',
);

final _absRe = RegExp(
  r'^(?:(\d{4})-)?(\d{2})-(\d{2})'
  r'(?:\s*(\d{1,2}):(\d{2}))?$',
);

final _deltaRe = RegExp(r'([+-]\d+)([dhm])');
final _clockOnlyRe = RegExp(r'^(\d{1,2}):(\d{2})$');

const _weekdays = <String, Weekday>{
  'mon': Weekday.mon,
  'tue': Weekday.tue,
  'wed': Weekday.wed,
  'thu': Weekday.thu,
  'fri': Weekday.fri,
  'sat': Weekday.sat,
  'sun': Weekday.sun,
};

DateSpec _parseDatetime(String tok) {
  if (tok.isEmpty) throw _ParseException(ParseError.malformedDatetime);
  switch (tok[0]) {
    case 't':
      return _parseToday(tok);
    case 'n':
      return _parseNow(tok);
    default:
      return _parseAbsolute(tok, ParseError.malformedDatetime);
  }
}

DateSpec _parseToday(String tok) {
  final m = _todayRe.firstMatch(tok);
  if (m == null) throw _ParseException(ParseError.malformedDatetime);
  int? offset;
  DateUnit? unit;
  if (m.group(1) != null) {
    offset = int.parse(m.group(1)!);
    unit = m.group(2) == 'w' ? DateUnit.week : DateUnit.day;
  }
  final weekday = m.group(3) == null ? null : _weekdays[m.group(3)!];
  final clock = m.group(4) == null
      ? null
      : _clock(int.parse(m.group(4)!), int.parse(m.group(5)!));
  return TodayAnchor(
      offset: offset, offsetUnit: unit, weekday: weekday, clock: clock);
}

DateSpec _parseNow(String tok) =>
    NowAnchor(_parseDeltas(tok.substring(1), ParseError.malformedDatetime));

AbsoluteDate _parseAbsolute(String tok, ParseError onError) {
  final m = _absRe.firstMatch(tok);
  if (m == null) throw _ParseException(onError);
  final year = m.group(1) == null ? null : int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final day = int.parse(m.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    throw _ParseException(ParseError.invalidDate);
  }
  final clock = m.group(4) == null
      ? null
      : _clock(int.parse(m.group(4)!), int.parse(m.group(5)!));
  return AbsoluteDate(year: year, month: month, day: day, clock: clock);
}

EndpointSpec _parseEndpoint(String tok) {
  if (tok.isEmpty) throw _ParseException(ParseError.malformedEndpoint);
  final c = tok[0];
  if (c == '+' || c == '-') {
    return DurationEndpoint(_parseDeltas(tok, ParseError.malformedEndpoint));
  }
  final cm = _clockOnlyRe.firstMatch(tok);
  if (cm != null) {
    return ClockEndpoint(
        _clock(int.parse(cm.group(1)!), int.parse(cm.group(2)!)));
  }
  return AbsoluteEndpoint(_parseAbsolute(tok, ParseError.malformedEndpoint));
}

List<Delta> _parseDeltas(String body, ParseError onError) {
  final matches = _deltaRe.allMatches(body).toList();
  final consumed = matches.map((m) => m.group(0)!).join();
  if (matches.isEmpty || consumed != body) {
    throw _ParseException(onError);
  }
  return [
    for (final m in matches)
      Delta(
        int.parse(m.group(1)!),
        switch (m.group(2)!) {
          'd' => TimeUnit.day,
          'h' => TimeUnit.hour,
          _ => TimeUnit.minute,
        },
      ),
  ];
}

Clock _clock(int h, int m) {
  if (h < 0 || h > 23 || m < 0 || m > 59) {
    throw _ParseException(ParseError.invalidClock);
  }
  return Clock(h, m);
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `dart test test/parser_test.dart`
Expected: PASS — all `parse()` tests green.

- [ ] **Step 6: Commit**

```bash
git add lib/dewbead.dart lib/src/parser.dart test/parser_test.dart
git commit -m "feat: stage-1 parser (NOW-free syntax to AST)" \
  -m "Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 4: Stage-2 resolver (`resolver.dart`)

Tested with hand-built ASTs + fixed NOW. Covers spec §5 (ClockEndpoint midnight rollover; AbsoluteEndpoint start-based year inference), §6 (all-day), §7 (week/weekday/carry/year), §8 (review flags).

**Files:**
- Create: `lib/src/resolver.dart`
- Modify: `lib/dewbead.dart` (add export)
- Test: `test/resolver_test.dart`

- [ ] **Step 1: Write the failing test** — `test/resolver_test.dart`

```dart
import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 3, 10, 9, 0); // Tuesday, local

  DewbeadAst ev(DateSpec when, {EndpointSpec? end, String title = 'x'}) =>
      DewbeadAst(
          type: DewbeadType.event, when: when, endpoint: end, title: title);

  group('today anchor', () {
    test('offset day + clock', () {
      final e = resolve(
          ev(const TodayAnchor(
              offset: 1, offsetUnit: DateUnit.day, clock: Clock(15, 0))),
          now);
      expect(e.start, DateTime(2026, 3, 11, 15, 0));
      expect(e.isAllDay, isFalse);
    });
    test('weekday in current week (Monday start)', () {
      final e = resolve(
          ev(const TodayAnchor(weekday: Weekday.fri, clock: Clock(19, 0))), now);
      expect(e.start, DateTime(2026, 3, 13, 19, 0));
    });
    test('week offset + weekday, all-day', () {
      final e = resolve(
          ev(const TodayAnchor(
              offset: 3, offsetUnit: DateUnit.week, weekday: Weekday.thu)),
          now);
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
          ev(const NowAnchor(
              [Delta(1, TimeUnit.day), Delta(1, TimeUnit.hour)])),
          now);
      expect(e.start, DateTime(2026, 3, 11, 10, 0));
    });
  });

  group('absolute date + year inference', () {
    test('explicit year, no flag', () {
      final e = resolve(
          const DewbeadAst(
              type: DewbeadType.todo,
              when: AbsoluteDate(year: 2026, month: 3, day: 15),
              title: '제출'),
          now);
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
              title: '제출'),
          now);
      expect(e.end, DateTime(2026, 3, 15));
      expect(e.review, contains(ReviewFlag.inferredDate));
    });
    test('MM-DD past rolls to next year', () {
      final e = resolve(
          const DewbeadAst(
              type: DewbeadType.todo,
              when: AbsoluteDate(month: 3, day: 5),
              title: '제출'),
          now);
      expect(e.end, DateTime(2027, 3, 5));
      expect(e.review, contains(ReviewFlag.inferredDate));
    });
  });

  group('endpoints', () {
    test('duration', () {
      final e = resolve(
          ev(const TodayAnchor(
              offset: 1, offsetUnit: DateUnit.day, clock: Clock(15, 0)),
              end: const DurationEndpoint([Delta(85, TimeUnit.minute)])),
          now);
      expect(e.start, DateTime(2026, 3, 11, 15, 0));
      expect(e.end, DateTime(2026, 3, 11, 16, 25));
    });
    test('(a) clock endpoint crossing midnight rolls +1 day', () {
      final e = resolve(
          ev(const TodayAnchor(
              offset: 1, offsetUnit: DateUnit.day, clock: Clock(22, 0)),
              end: const ClockEndpoint(Clock(2, 0))),
          now);
      expect(e.start, DateTime(2026, 3, 11, 22, 0));
      expect(e.end, DateTime(2026, 3, 12, 2, 0));
    });
    test('(b) clock endpoint not crossing midnight stays same day', () {
      final e = resolve(
          ev(const TodayAnchor(
              offset: 1, offsetUnit: DateUnit.day, clock: Clock(14, 0)),
              end: const ClockEndpoint(Clock(16, 0))),
          now);
      expect(e.start, DateTime(2026, 3, 11, 14, 0));
      expect(e.end, DateTime(2026, 3, 11, 16, 0));
    });
    test('(c) absolute endpoint infers year from start, not now', () {
      final e = resolve(
          ev(const AbsoluteDate(year: 2026, month: 12, day: 30, clock: Clock(9, 0)),
              end: const AbsoluteEndpoint(
                  AbsoluteDate(month: 1, day: 2, clock: Clock(18, 0)))),
          now);
      expect(e.start, DateTime(2026, 12, 30, 9, 0));
      expect(e.end, DateTime(2027, 1, 2, 18, 0));
    });
  });

  group('review flags', () {
    test('empty title -> partialInfo', () {
      final e = resolve(
          ev(const TodayAnchor(offset: 1, offsetUnit: DateUnit.day), title: ''),
          now);
      expect(e.review, contains(ReviewFlag.partialInfo));
    });
    test('inferredTitle set when title absent from sourceText', () {
      final e = resolve(
          ev(const TodayAnchor(offset: 1, offsetUnit: DateUnit.day),
              title: '미팅'),
          now,
          sourceText: '내일 회의 잡아줘');
      expect(e.review, contains(ReviewFlag.inferredTitle));
    });
    test('inferredTitle NOT set when normalized title is a substring', () {
      final e = resolve(
          ev(const TodayAnchor(offset: 1, offsetUnit: DateUnit.day),
              title: '갈매기'),
          now,
          sourceText: '공연명: 갈매기 보러가자');
      expect(e.review, isNot(contains(ReviewFlag.inferredTitle)));
    });
    test('inferredTitle held when sourceText omitted', () {
      final e = resolve(
          ev(const TodayAnchor(offset: 1, offsetUnit: DateUnit.day),
              title: '미팅'),
          now);
      expect(e.review, isNot(contains(ReviewFlag.inferredTitle)));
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
```

- [ ] **Step 2: Add the export** — `lib/dewbead.dart` (final form for this task)

```dart
export 'src/ast.dart';
export 'src/parser.dart';
export 'src/resolver.dart';
export 'src/types.dart';
```

- [ ] **Step 3: Run test to verify it fails**

Run: `dart test test/resolver_test.dart`
Expected: FAIL — `resolve` not defined.

- [ ] **Step 4: Implement** — `lib/src/resolver.dart`

```dart
import 'ast.dart';
import 'types.dart';

/// Stage 2: resolve a [DewbeadAst] against [now] into a [ParsedEvent].
///
/// [now] is a local wall-clock; results are local [DateTime]s in NOW's zone
/// (never UTC). [sourceText], when supplied, is the original natural-language
/// text and enables the [ReviewFlag.inferredTitle] check. Total function: a
/// valid AST always resolves.
ParsedEvent resolve(DewbeadAst ast, DateTime now, {String? sourceText}) {
  if (ast.type == DewbeadType.none) {
    return const ParsedEvent(type: DewbeadType.none);
  }

  final r = _resolveDate(ast.when!, now);

  DateTime? start;
  DateTime? end;
  if (ast.type == DewbeadType.todo) {
    end = r.dt; // deadline routed to end; start stays null
  } else {
    start = r.dt;
    if (ast.endpoint != null) {
      end = _resolveEndpoint(ast.endpoint!, start);
    }
  }

  final review = <ReviewFlag>{};
  if (ast.title == null || ast.title!.isEmpty) {
    review.add(ReviewFlag.partialInfo);
  }
  if (r.inferredDate) review.add(ReviewFlag.inferredDate);
  if (sourceText != null && _isInferredTitle(ast.title, sourceText)) {
    review.add(ReviewFlag.inferredTitle);
  }

  return ParsedEvent(
    type: ast.type,
    title: ast.title,
    isAllDay: r.isAllDay,
    start: start,
    end: end,
    location: ast.location,
    review: review,
  );
}

typedef _Resolved = ({DateTime dt, bool isAllDay, bool inferredDate});

_Resolved _resolveDate(DateSpec spec, DateTime now) {
  switch (spec) {
    case TodayAnchor a:
      return _resolveToday(a, now);
    case NowAnchor a:
      return (
        dt: now.add(_sumDeltas(a.deltas)),
        isAllDay: false,
        inferredDate: false,
      );
    case AbsoluteDate a:
      return _resolveAbsolute(a, now);
  }
}

_Resolved _resolveToday(TodayAnchor a, DateTime now) {
  var date = DateTime(now.year, now.month, now.day);
  if (a.offset != null) {
    final days = a.offsetUnit == DateUnit.week ? a.offset! * 7 : a.offset!;
    date = DateTime(date.year, date.month, date.day + days);
  }
  if (a.weekday != null) {
    // Dart DateTime.weekday: Mon=1..Sun=7 (ISO).
    final monday =
        DateTime(date.year, date.month, date.day - (date.weekday - 1));
    final targetIso = a.weekday!.index + 1;
    date = DateTime(monday.year, monday.month, monday.day + (targetIso - 1));
  }
  if (a.clock != null) {
    return (
      dt: DateTime(
          date.year, date.month, date.day, a.clock!.hour, a.clock!.minute),
      isAllDay: false,
      inferredDate: false,
    );
  }
  return (dt: date, isAllDay: true, inferredDate: false);
}

_Resolved _resolveAbsolute(AbsoluteDate a, DateTime now) {
  final inferred = a.year == null;
  var year = a.year ?? now.year;
  if (inferred) {
    final today = DateTime(now.year, now.month, now.day);
    if (DateTime(year, a.month, a.day).isBefore(today)) year += 1;
  }
  if (a.clock != null) {
    return (
      dt: DateTime(year, a.month, a.day, a.clock!.hour, a.clock!.minute),
      isAllDay: false,
      inferredDate: inferred,
    );
  }
  return (
    dt: DateTime(year, a.month, a.day),
    isAllDay: true,
    inferredDate: inferred,
  );
}

DateTime _resolveEndpoint(EndpointSpec ep, DateTime start) {
  switch (ep) {
    case DurationEndpoint d:
      return start.add(_sumDeltas(d.deltas));
    case ClockEndpoint c:
      var end = DateTime(
          start.year, start.month, start.day, c.clock.hour, c.clock.minute);
      // spec §5: clock-only end inherits start's date; roll +1 day if earlier.
      if (end.isBefore(start)) end = end.add(const Duration(days: 1));
      return end;
    case AbsoluteEndpoint a:
      // spec §5: omitted end year is inferred from START, not NOW.
      final d = a.date;
      DateTime build(int y) => d.clock != null
          ? DateTime(y, d.month, d.day, d.clock!.hour, d.clock!.minute)
          : DateTime(y, d.month, d.day);
      var year = d.year ?? start.year;
      if (d.year == null && build(year).isBefore(start)) year += 1;
      return build(year);
  }
}

Duration _sumDeltas(List<Delta> deltas) {
  var dur = Duration.zero;
  for (final d in deltas) {
    dur += switch (d.unit) {
      TimeUnit.day => Duration(days: d.signedValue),
      TimeUnit.hour => Duration(hours: d.signedValue),
      TimeUnit.minute => Duration(minutes: d.signedValue),
    };
  }
  return dur;
}

// Strips whitespace + Unicode punctuation/symbols, lowercases. v1 baseline;
// aggressiveness (jamo, lookalikes) is an open §11 tuning item.
final _stripRe = RegExp(r'[\s\p{P}\p{S}]+', unicode: true);

String _normalizeTitle(String s) => s.replaceAll(_stripRe, '').toLowerCase();

bool _isInferredTitle(String? title, String sourceText) {
  if (title == null || title.isEmpty) return false; // covered by partialInfo
  final t = _normalizeTitle(title);
  if (t.isEmpty) return false; // title was all punctuation → cannot judge
  return !_normalizeTitle(sourceText).contains(t);
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `dart test test/resolver_test.dart`
Expected: PASS — all resolver edge cases green, incl. (a)(b)(c).

- [ ] **Step 6: Commit**

```bash
git add lib/dewbead.dart lib/src/resolver.dart test/resolver_test.dart
git commit -m "feat: stage-2 resolver (NOW-based absolutization + review flags)" \
  -m "Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 5: Combined facade (`facade.dart`)

**Files:**
- Create: `lib/src/facade.dart`
- Modify: `lib/dewbead.dart` (add export)
- Test: `test/facade_test.dart`

- [ ] **Step 1: Write the failing test** — `test/facade_test.dart`

```dart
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
    expect((r as Ok<ParsedEvent>).value.review,
        contains(ReviewFlag.inferredTitle));
  });
}
```

- [ ] **Step 2: Add the export** — `lib/dewbead.dart` (final form)

```dart
export 'src/ast.dart';
export 'src/facade.dart';
export 'src/parser.dart';
export 'src/resolver.dart';
export 'src/types.dart';
```

- [ ] **Step 3: Run test to verify it fails**

Run: `dart test test/facade_test.dart`
Expected: FAIL — `parseDewbead` not defined.

- [ ] **Step 4: Implement** — `lib/src/facade.dart`

```dart
import 'ast.dart';
import 'parser.dart';
import 'resolver.dart';
import 'types.dart';

/// Parse and resolve a dewbead line in one call.
///
/// Runs stage-1 [parse]; on success runs stage-2 [resolve] with [now] and the
/// optional [sourceText]. Returns [Ok] with a [ParsedEvent], or [Err].
ParseResult parseDewbead(String dewbead, DateTime now, {String? sourceText}) {
  switch (parse(dewbead)) {
    case Ok(:final value):
      return Ok(resolve(value, now, sourceText: sourceText));
    case Err(:final reason, :final rawInput):
      return Err(reason, rawInput);
  }
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `dart test test/facade_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add lib/dewbead.dart lib/src/facade.dart test/facade_test.dart
git commit -m "feat: parseDewbead facade chaining parse + resolve" \
  -m "Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 6: Golden tests (spec §9 + midnight regression)

End-to-end through `parseDewbead`, comparing full `ParsedEvent` via `==`. The 13 spec §9 rows (example 5 corrected to `03-11 10:00`) plus the `†` midnight-crossover regression row from the design doc.

**Files:**
- Create: `test/golden_test.dart`

- [ ] **Step 1: Write the test** — `test/golden_test.dart`

```dart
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
    ('Et+1d15:00>회의',
        ParsedEvent(type: DewbeadType.event, title: '회의', start: DateTime(2026, 3, 11, 15, 0))),
    ('Et+1d15:00~+1h>회의',
        ParsedEvent(type: DewbeadType.event, title: '회의', start: DateTime(2026, 3, 11, 15, 0), end: DateTime(2026, 3, 11, 16, 0))),
    ('En+1h>콜',
        ParsedEvent(type: DewbeadType.event, title: '콜', start: DateTime(2026, 3, 10, 10, 0))),
    ('En+30m>도착',
        ParsedEvent(type: DewbeadType.event, title: '도착', start: DateTime(2026, 3, 10, 9, 30))),
    ('En+1d1h>픽업',
        ParsedEvent(type: DewbeadType.event, title: '픽업', start: DateTime(2026, 3, 11, 10, 0))),
    ('Et+1d14:00~16:00>미팅',
        ParsedEvent(type: DewbeadType.event, title: '미팅', start: DateTime(2026, 3, 11, 14, 0), end: DateTime(2026, 3, 11, 16, 0))),
    ('Et.fri19:00~+85m@소극장>공연',
        ParsedEvent(type: DewbeadType.event, title: '공연', location: '소극장', start: DateTime(2026, 3, 13, 19, 0), end: DateTime(2026, 3, 13, 20, 25))),
    ('Et+3w.thu>워크숍',
        ParsedEvent(type: DewbeadType.event, title: '워크숍', isAllDay: true, start: DateTime(2026, 4, 2))),
    ('Et+1w.mon>',
        ParsedEvent(type: DewbeadType.event, title: '', isAllDay: true, start: DateTime(2026, 3, 16), review: {ReviewFlag.partialInfo})),
    ('Et+3d>정산',
        ParsedEvent(type: DewbeadType.event, title: '정산', isAllDay: true, start: DateTime(2026, 3, 13))),
    ('T03-15>제출',
        ParsedEvent(type: DewbeadType.todo, title: '제출', isAllDay: true, end: DateTime(2026, 3, 15), review: {ReviewFlag.inferredDate})),
    ('T2026-03-15>제출',
        ParsedEvent(type: DewbeadType.todo, title: '제출', isAllDay: true, end: DateTime(2026, 3, 15))),
    ('N', ParsedEvent(type: DewbeadType.none)),
    // † beyond §9 — ClockEndpoint midnight rollover (spec §5).
    ('Et+1d22:00~02:00>마감조',
        ParsedEvent(type: DewbeadType.event, title: '마감조', start: DateTime(2026, 3, 11, 22, 0), end: DateTime(2026, 3, 12, 2, 0))),
  ];

  for (final (line, want) in cases) {
    test('golden: $line', () => expect(ok(line), equals(want)));
  }
}
```

- [ ] **Step 2: Run the full suite**

Run: `dart test`
Expected: PASS — every golden row plus all earlier suites. (If example 5 were left at `11:00` it would fail here — it must be `10:00`.)

- [ ] **Step 3: Commit**

```bash
git add test/golden_test.dart
git commit -m "test: spec §9 golden examples + midnight-crossover regression" \
  -m "Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

### Task 7: Example, README, and final quality gate

**Files:**
- Modify: `example/dewbead_example.dart` (replace scaffold using `Awesome`)
- Modify: `README.md`
- Modify: `CHANGELOG.md`

- [ ] **Step 1: Replace the example** — `example/dewbead_example.dart`

```dart
import 'package:dewbead/dewbead.dart';

void main() {
  final now = DateTime.now();
  const lines = ['Et+1d15:00>회의', 'T03-15>제출', 'N', 'oops'];
  for (final line in lines) {
    switch (parseDewbead(line, now)) {
      case Ok(:final value):
        print('$line -> $value');
      case Err(:final reason):
        print('$line -> error: $reason');
    }
  }
}
```

- [ ] **Step 2: Write the README** — `README.md`

```markdown
# dewbead

Pure-Dart parser for `dewbead` lines — the single-line output format of the
`dewdrop` schedule-extraction model. Turns one line into a structured
`ParsedEvent`. No runtime dependencies.

## Design: two stages, NOW isolated

The model never knows the current time. So does the parser's stage 1:

- `parse(String) -> AstResult` — pure syntax, **never touches NOW**.
- `resolve(DewbeadAst, DateTime now, {String? sourceText}) -> ParsedEvent` —
  the only place NOW is used (weekday/week math, carry, year inference,
  endpoint computation, review flags).
- `parseDewbead(String, DateTime now, {String? sourceText}) -> ParseResult` —
  runs both.

Parsing never throws: failures come back as `Err(reason, rawInput)`.

## Grammar (summary)

```
line       = "N" | type body
type       = "E" (event) | "T" (todo)
body       = when ["@" location] ">" title
when       = datetime ["~" endpoint]      // "~" is event-only
datetime   = t-anchor | n-anchor | absolute
t-anchor   = "t" [±Nd|±Nw] [".WD"] [hh:mm]   // date anchor; no h/m
n-anchor   = "n" {±N(d|h|m)}                 // now anchor; no clock
absolute   = (yyyy-)mm-dd [hh:mm]
endpoint   = "+"… duration | hh:mm (date from start) | absolute
```

- All-day when no clock is present (`n`-anchors are never all-day).
- Week = Monday start (ISO-8601). `t+Nw` = `+N*7` days.
- ClockEndpoint earlier than start rolls to the next day (`22:00~02:00`).
- AbsoluteEndpoint with omitted year infers from **start**, not NOW.

## Usage

```dart
import 'package:dewbead/dewbead.dart';

void main() {
  final now = DateTime.now(); // local wall-clock; result keeps this offset
  switch (parseDewbead('Et+1d15:00~+1h@회의실>스탠드업', now)) {
    case Ok(:final value):
      print(value.start);    // 2026-03-11 15:00 (local)
      print(value.end);      // 2026-03-11 16:00
      print(value.location); // 회의실
    case Err(:final reason):
      print('parse failed: $reason');
  }
}
```

## Time zones

`start`/`end` are naive local `DateTime`s carrying the wall-clock in NOW's
zone. The library never converts to UTC, so `toIso8601String()` never emits
`Z`. If you need an explicit zone, apply it at your app boundary.

## Known limitations (v1)

- No per-month day/leap validation: `02-30` rolls over via `DateTime`
  normalization (→ `03-02`).
- Model-owned review flags (`vague_time`, etc.) are not yet carried on the
  line; only code flags (`inferredDate`, `inferredTitle`, `partialInfo`) are
  emitted. `inferredTitle` normalization aggressiveness is still being tuned.

See `dewbead-v1.md` for the full format specification.
```

- [ ] **Step 3: Update the changelog** — `CHANGELOG.md`

```markdown
## 1.0.0

- Initial dewbead v1 parser: two-stage `parse` / `resolve` / `parseDewbead`,
  `ParsedEvent` + `Result`/`ParseError`, spec §9 golden coverage.
```

- [ ] **Step 4: Format, analyze, and run the full suite**

Run:
```bash
dart format .
dart analyze
dart test
```
Expected: `dart format` reports formatted files; `dart analyze` prints `No issues found!`; `dart test` prints `All tests passed!`.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "docs: example, README, changelog; final format + analyze pass" \
  -m "Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

---

## Done criteria

- `dart analyze` → No issues found.
- `dart test` → all suites pass, including the 13 spec §9 golden rows (example 5 = `03-11 10:00`) and the midnight-crossover regression.
- Stage 1 (`parse`) is provably NOW-free: `test/parser_test.dart` calls it with no `DateTime`.
- No runtime dependencies beyond `dart:core`.
