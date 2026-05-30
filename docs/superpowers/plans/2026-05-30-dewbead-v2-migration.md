# dewbead v2 Migration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the v1 dewbead parser with a v2 implementation (date_part/time_part split, anchor-as-unit `t`/`w`/`mo`, `n` relative time, unified `duration|datetime` endpoint, `;;` multi-record) and bump the package to 0.2.0.

**Architecture:** Keep the existing two-stage NOW-isolated pipeline. Stage 1 `parse(document)` splits on `;;` and parses each record into a `DewbeadAst` without touching NOW, returning `({List<DewbeadAst> asts, List<RecordError> errors})`. Stage 2 `resolve(ast, now)` absolutizes one record into a `ParsedEvent`. The facade `parseDewbead` maps stage 1 results through `resolve` into a `ParseResult { events, errors }`. The `Result/Ok/Err` sealed types are removed in favor of partitioned `ParseResult` + `RecordError`.

**Tech Stack:** Pure Dart (SDK ^3.12.0), `package:test`, `dart analyze`/`dart format`. No runtime dependencies. No `package:collection`.

**Spec reference:** `docs/superpowers/specs/2026-05-30-dewbead-v2-migration-design.md` and `dewbead-v2.md`.

---

## File Structure

| File | Responsibility | Action |
|---|---|---|
| `lib/src/types.dart` | Public value types: `DewbeadType`, `ReviewFlag`, `ParseError`, `ParsedEvent`, `ParseResult`, `RecordError` | Modify (rewrite) |
| `lib/src/ast.dart` | NOW-free AST: `DatePart`/`TimePart`/`Datetime`/`EndpointSpec`/`DewbeadAst`, `Delta`/`TimeUnit`/`Weekday` | Modify (rewrite) |
| `lib/src/parser.dart` | Stage 1: `parse(document)` → asts + errors (no NOW) | Modify (rewrite) |
| `lib/src/resolver.dart` | Stage 2: `resolve(ast, now)` → `ParsedEvent` | Modify (rewrite) |
| `lib/src/facade.dart` | `parseDewbead(document, now)` → `ParseResult` | Modify (rewrite) |
| `lib/dewbead.dart` | Library exports | Keep (no change needed) |
| `test/types_test.dart` | `ParsedEvent`/`ParseResult`/`RecordError` equality | Modify (rewrite) |
| `test/ast_test.dart` | AST node equality | Modify (rewrite) |
| `test/parser_test.dart` | Stage 1 syntax + errors + `;;` | Modify (rewrite) |
| `test/resolver_test.dart` | Stage 2 absolutization + flags | Modify (rewrite) |
| `test/facade_test.dart` | `parseDewbead` mapping | Modify (rewrite) |
| `test/golden_test.dart` | v2 §9 golden cases | Modify (rewrite) |
| `pubspec.yaml` | version 0.2.0 | Modify |
| `CHANGELOG.md` | 0.2.0 entry | Modify |
| `README.md` | v2 docs | Modify (rewrite) |
| `example/dewbead_example.dart` | v2 usage | Modify (rewrite) |

**Build order:** types → ast → parser → resolver → facade → golden → docs/version. Each lower layer compiles before the layer above it imports it.

**Note on TDD flow:** Because this is a full rewrite of mutually-importing files, the test files are rewritten *together with* their source file in the same task (the old tests reference deleted v1 types and would break compilation otherwise). Within each task we still write the test first, watch it fail, then implement.

---

## Task 1: Rewrite public types (`types.dart`)

**Files:**
- Modify: `lib/src/types.dart`
- Test: `test/types_test.dart`

- [ ] **Step 1: Replace `test/types_test.dart` with the v2 failing test**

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

  test('DewbeadType has only event and todo', () {
    expect(DewbeadType.values, [DewbeadType.event, DewbeadType.todo]);
  });

  test('ReviewFlag has only the three code-owned flags', () {
    expect(ReviewFlag.values, [
      ReviewFlag.partialInfo,
      ReviewFlag.inferredDate,
      ReviewFlag.inferredTitle,
    ]);
  });

  test('RecordError equality', () {
    expect(
      const RecordError(ParseError.empty, 'raw'),
      equals(const RecordError(ParseError.empty, 'raw')),
    );
    expect(
      const RecordError(ParseError.empty, 'raw'),
      isNot(equals(const RecordError(ParseError.notADewbead, 'raw'))),
    );
  });

  test('ParseResult equality on events + errors', () {
    final a = ParseResult(
      events: [ParsedEvent(type: DewbeadType.event, title: 'x')],
      errors: const [RecordError(ParseError.empty, 'z')],
    );
    final b = ParseResult(
      events: [ParsedEvent(type: DewbeadType.event, title: 'x')],
      errors: const [RecordError(ParseError.empty, 'z')],
    );
    expect(a, equals(b));
  });
}
```

- [ ] **Step 2: Run the test to verify it fails to compile**

Run: `dart test test/types_test.dart`
Expected: FAIL — `RecordError`/`ParseResult` undefined, `DewbeadType.none` still present.

- [ ] **Step 3: Rewrite `lib/src/types.dart`**

```dart
/// What a dewbead record represents.
enum DewbeadType {
  /// A timed/dated event the user attends.
  event,

  /// A deadline-style item; its time is the due date.
  todo,
}

/// Code-owned review hints attached to a [ParsedEvent].
///
/// v2 carries no model-owned flags (`vague_time` etc. are out of scope, §8).
/// [partialInfo]: empty title. [inferredDate]: a year was filled into an
/// `MM-DD`, or an `mo` day was clamped to month-end. [inferredTitle]: the title
/// is absent from the supplied source text.
enum ReviewFlag { partialInfo, inferredDate, inferredTitle }

/// Why a dewbead record could not be parsed.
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
      // length guard + containsAll == order-independent Set equality.
      other.review.length == review.length &&
      other.review.containsAll(review);

  @override
  int get hashCode => Object.hash(
    type,
    title,
    isAllDay,
    start,
    end,
    location,
    Object.hashAllUnordered(review),
  );

  @override
  String toString() =>
      'ParsedEvent(type: $type, title: $title, isAllDay: $isAllDay, '
      'start: $start, end: $end, location: $location, review: $review)';
}

/// One failed record from a parse: [reason] and the raw segment [rawInput].
class RecordError {
  final ParseError reason;
  final String rawInput;
  const RecordError(this.reason, this.rawInput);

  @override
  bool operator ==(Object other) =>
      other is RecordError &&
      other.reason == reason &&
      other.rawInput == rawInput;

  @override
  int get hashCode => Object.hash(reason, rawInput);

  @override
  String toString() => 'RecordError($reason, "$rawInput")';
}

/// Result of parsing a document: successfully [events] plus per-record
/// [errors]. A document of `N` yields both lists empty.
class ParseResult {
  final List<ParsedEvent> events;
  final List<RecordError> errors;
  const ParseResult({this.events = const [], this.errors = const []});

  @override
  bool operator ==(Object other) =>
      other is ParseResult &&
      _listEq(other.events, events) &&
      _listEq(other.errors, errors);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(events),
    Object.hashAll(errors),
  );

  @override
  String toString() => 'ParseResult(events: $events, errors: $errors)';
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `dart test test/types_test.dart`
Expected: FAIL to compile still — other libraries (`ast.dart`, `parser.dart`, etc.) still reference removed `Result`/`Ok`/`Err` and `DewbeadType.none`. This is expected; the package won't compile until Task 5. To check Task 1 in isolation, instead run:

Run: `dart analyze lib/src/types.dart`
Expected: No issues for `types.dart` itself (it has no dependents inside the file).

- [ ] **Step 5: Commit**

```bash
git add lib/src/types.dart test/types_test.dart
git commit -m "feat(types): v2 ParseResult/RecordError, drop Result and none/model flags"
```

---

## Task 2: Rewrite the AST (`ast.dart`)

**Files:**
- Modify: `lib/src/ast.dart`
- Test: `test/ast_test.dart`

- [ ] **Step 1: Replace `test/ast_test.dart` with the v2 failing test**

```dart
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
    const dt = Datetime(
      date: TodayDate(1),
      time: ClockTime(15, 0),
    );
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
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `dart analyze test/ast_test.dart`
Expected: FAIL — `ClockTime`, `Datetime`, `TodayDate`, `WeekDate`, `MonthDate`, `RelativeTime`, `DurationEndpoint` not defined as specified (old `Clock`/`TodayAnchor` etc. still present).

- [ ] **Step 3: Rewrite `lib/src/ast.dart`**

```dart
import 'types.dart';

/// Unit for a [Delta] amount.
enum TimeUnit { day, hour, minute }

/// Day of week. Enum index 0..6 maps to ISO 1..7 (Mon..Sun).
enum Weekday { mon, tue, wed, thu, fri, sat, sun }

/// A signed relative amount, e.g. `+85m` -> `Delta(85, minute)`.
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

// ── date_part ──────────────────────────────────────────────────────────────

/// The date component of a datetime — NOW-free. The anchor *is* the offset unit.
sealed class DatePart {
  const DatePart();
}

/// `t [±N]` — today + N days. [offset] 0 means today.
final class TodayDate extends DatePart {
  final int offset;
  const TodayDate(this.offset);

  @override
  bool operator ==(Object other) =>
      other is TodayDate && other.offset == offset;
  @override
  int get hashCode => offset.hashCode;
  @override
  String toString() => 'TodayDate($offset)';
}

/// `w [±N] . WD` — the [weekday] of the week N weeks from now (Monday start).
final class WeekDate extends DatePart {
  final int offset;
  final Weekday weekday;
  const WeekDate(this.offset, this.weekday);

  @override
  bool operator ==(Object other) =>
      other is WeekDate && other.offset == offset && other.weekday == weekday;
  @override
  int get hashCode => Object.hash(offset, weekday);
  @override
  String toString() => 'WeekDate($offset, $weekday)';
}

/// `mo [±N] . D` — day [dom] of the month N months from now.
final class MonthDate extends DatePart {
  final int offset;
  final int dom;
  const MonthDate(this.offset, this.dom);

  @override
  bool operator ==(Object other) =>
      other is MonthDate && other.offset == offset && other.dom == dom;
  @override
  int get hashCode => Object.hash(offset, dom);
  @override
  String toString() => 'MonthDate($offset, $dom)';
}

/// `(yyyy-)mm-dd`. [year] null -> inferred in resolve.
final class AbsoluteDate extends DatePart {
  final int? year;
  final int month;
  final int day;
  const AbsoluteDate({this.year, required this.month, required this.day});

  @override
  bool operator ==(Object other) =>
      other is AbsoluteDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;
  @override
  int get hashCode => Object.hash(year, month, day);
  @override
  String toString() => 'AbsoluteDate($year, $month, $day)';
}

// ── time_part ──────────────────────────────────────────────────────────────

/// The optional time component after `/`. Absence means all-day.
sealed class TimePart {
  const TimePart();
}

/// `HH:MM` — an absolute 24-hour wall-clock time.
final class ClockTime extends TimePart {
  final int hour;
  final int minute;
  const ClockTime(this.hour, this.minute);

  @override
  bool operator ==(Object other) =>
      other is ClockTime && other.hour == hour && other.minute == minute;
  @override
  int get hashCode => Object.hash(hour, minute);
  @override
  String toString() => 'ClockTime($hour:$minute)';
}

/// `n ±N…` — added to NOW. The owning date_part is always `t` at offset 0.
final class RelativeTime extends TimePart {
  final List<Delta> deltas;
  const RelativeTime(this.deltas);

  @override
  bool operator ==(Object other) =>
      other is RelativeTime && _deltaEq(other.deltas, deltas);
  @override
  int get hashCode => Object.hashAll(deltas);
  @override
  String toString() => 'RelativeTime($deltas)';
}

// ── datetime ───────────────────────────────────────────────────────────────

/// `date_part [/time_part]`. [time] null -> all-day.
class Datetime {
  final DatePart date;
  final TimePart? time;
  const Datetime({required this.date, this.time});

  @override
  bool operator ==(Object other) =>
      other is Datetime && other.date == date && other.time == time;
  @override
  int get hashCode => Object.hash(date, time);
  @override
  String toString() => 'Datetime($date, $time)';
}

// ── endpoint ───────────────────────────────────────────────────────────────

/// The `~` endpoint token (event only) — NOW-free.
sealed class EndpointSpec {
  const EndpointSpec();
}

/// `~+90m` — duration added to start. First char of the token is `+`/`-`.
final class DurationEndpoint extends EndpointSpec {
  final List<Delta> deltas;
  const DurationEndpoint(this.deltas);

  @override
  bool operator ==(Object other) =>
      other is DurationEndpoint && _deltaEq(other.deltas, deltas);
  @override
  int get hashCode => Object.hashAll(deltas);
  @override
  String toString() => 'DurationEndpoint($deltas)';
}

/// `~t+2/02:00` — a full end datetime (date always explicit).
final class DatetimeEndpoint extends EndpointSpec {
  final Datetime datetime;
  const DatetimeEndpoint(this.datetime);

  @override
  bool operator ==(Object other) =>
      other is DatetimeEndpoint && other.datetime == datetime;
  @override
  int get hashCode => datetime.hashCode;
  @override
  String toString() => 'DatetimeEndpoint($datetime)';
}

// ── record ─────────────────────────────────────────────────────────────────

/// Pure syntactic parse of one dewbead record (NOW-free).
final class DewbeadAst {
  final DewbeadType type;
  final Datetime when;
  final EndpointSpec? endpoint;
  final String? location;
  final String? title;
  const DewbeadAst({
    required this.type,
    required this.when,
    this.endpoint,
    this.location,
    this.title,
  });
}

bool _deltaEq(List<Delta> a, List<Delta> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
```

- [ ] **Step 4: Verify the new source file analyzes clean**

Run: `dart analyze lib/src/ast.dart`
Expected: "No issues found!" — `ast.dart` imports only the already-migrated `types.dart`.

Note: `test/ast_test.dart` imports the package facade, which still pulls in the v1 `parser.dart`/`resolver.dart`/`facade.dart`, so the package does not compile end-to-end yet. These AST tests first run green at Task 5. That intermediate-broken state is expected when rewriting mutually-importing files; do not run `dart test` here.

- [ ] **Step 5: Commit**

```bash
git add lib/src/ast.dart test/ast_test.dart
git commit -m "feat(ast): v2 DatePart/TimePart/Datetime/Endpoint nodes"
```

---

## Task 3: Rewrite the parser (`parser.dart`)

**Files:**
- Modify: `lib/src/parser.dart`
- Test: `test/parser_test.dart`

- [ ] **Step 1: Replace `test/parser_test.dart` with the v2 failing test**

```dart
import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  // Parse a single-record document and return its sole AST.
  DewbeadAst ast(String s) {
    final r = parse(s);
    expect(r.errors, isEmpty, reason: 'unexpected errors for "$s": ${r.errors}');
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
    test('empty -> single empty error', () {
      final r = parse('   ');
      expect(r.asts, isEmpty);
      expect(r.errors.single.reason, ParseError.empty);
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
      expect(
        ast('T03-15>x').when.date,
        const AbsoluteDate(month: 3, day: 15),
      );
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
      expect(
        (ast('Et/n+1d1h>x').when.time as RelativeTime).deltas,
        const [Delta(1, TimeUnit.day), Delta(1, TimeUnit.hour)],
      );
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
      expect((e as DurationEndpoint).deltas, const [Delta(85, TimeUnit.minute)]);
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `dart analyze test/parser_test.dart`
Expected: FAIL — `parse` still returns the old `AstResult`; `r.errors`/`r.asts` undefined.

- [ ] **Step 3: Rewrite `lib/src/parser.dart`**

```dart
import 'ast.dart';
import 'types.dart';

/// Result of stage-1 [parse]: successfully parsed [asts] plus per-record
/// [errors], preserving partial-failure semantics across `;;`.
typedef ParseAstResult = ({List<DewbeadAst> asts, List<RecordError> errors});

/// Stage 1: parse a dewbead document into ASTs without touching NOW.
///
/// Splits on `;;` (which titles/locations cannot contain) and parses each
/// record independently. A document of exactly `N` yields empty lists.
ParseAstResult parse(String document) {
  final s = document.trim();
  if (s.isEmpty) {
    return (asts: const [], errors: [RecordError(ParseError.empty, document)]);
  }
  if (s == 'N') return (asts: const [], errors: const []);

  final asts = <DewbeadAst>[];
  final errors = <RecordError>[];
  for (final raw in s.split(';;')) {
    final seg = raw.trim();
    try {
      asts.add(_parseRecord(seg));
    } on _ParseException catch (e) {
      errors.add(RecordError(e.reason, seg));
    }
  }
  return (asts: asts, errors: errors);
}

/// Internal control-flow exception carrying a [ParseError].
class _ParseException implements Exception {
  final ParseError reason;
  _ParseException(this.reason);
}

DewbeadAst _parseRecord(String s) {
  if (s.isEmpty) throw _ParseException(ParseError.empty);

  // 1. type (N is document-only; not a valid record).
  final DewbeadType type;
  switch (s[0]) {
    case 'E':
      type = DewbeadType.event;
    case 'T':
      type = DewbeadType.todo;
    default:
      throw _ParseException(ParseError.notADewbead);
  }

  // 2. title at first '>'.
  final gt = s.indexOf('>');
  if (gt < 0) throw _ParseException(ParseError.missingTitleMarker);
  final title = s.substring(gt + 1);
  var meta = s.substring(1, gt);

  // 3. location at first '@'. Empty location normalizes to null.
  String? location;
  final at = meta.indexOf('@');
  if (at >= 0) {
    final loc = meta.substring(at + 1);
    location = loc.isEmpty ? null : loc;
    meta = meta.substring(0, at);
  }

  // 4. when / endpoint split on '~'.
  final seg = meta.split('~');
  if (seg.length > 2) throw _ParseException(ParseError.multipleEndpoints);
  if (seg.length == 2 && type == DewbeadType.todo) {
    throw _ParseException(ParseError.todoWithEndpoint);
  }

  final when = _parseDatetime(seg[0], ParseError.malformedDatetime);
  final endpoint = seg.length == 2 ? _parseEndpoint(seg[1]) : null;
  return DewbeadAst(
    type: type,
    when: when,
    endpoint: endpoint,
    location: location,
    title: title,
  );
}

final _todayRe = RegExp(r'^t([+-]\d{1,9})?$');
final _weekRe = RegExp(r'^w([+-]\d{1,9})?\.(mon|tue|wed|thu|fri|sat|sun)$');
final _monthRe = RegExp(r'^mo([+-]\d{1,9})?\.(\d{1,2})$');
final _absRe = RegExp(r'^(?:(\d{4})-)?(\d{2})-(\d{2})$');
final _clockRe = RegExp(r'^(\d{1,2}):(\d{2})$');
final _deltaRe = RegExp(r'([+-]?\d{1,9})([dhm])');

const _weekdays = <String, Weekday>{
  'mon': Weekday.mon,
  'tue': Weekday.tue,
  'wed': Weekday.wed,
  'thu': Weekday.thu,
  'fri': Weekday.fri,
  'sat': Weekday.sat,
  'sun': Weekday.sun,
};

/// Parses `date_part [/time_part]`. [onError] is used for structural failures.
Datetime _parseDatetime(String tok, ParseError onError) {
  if (tok.isEmpty) throw _ParseException(onError);

  final slash = tok.indexOf('/');
  final dateTok = slash < 0 ? tok : tok.substring(0, slash);
  final timeTok = slash < 0 ? null : tok.substring(slash + 1);

  final date = _parseDatePart(dateTok, onError);

  if (timeTok == null) return Datetime(date: date);
  if (timeTok.contains('/')) throw _ParseException(onError); // extra slash

  if (timeTok.startsWith('n')) {
    // Relative time is "from now": only valid on `t` at offset 0.
    if (date is! TodayDate || date.offset != 0) {
      throw _ParseException(onError);
    }
    return Datetime(
      date: date,
      time: RelativeTime(_parseDeltas(timeTok.substring(1), onError)),
    );
  }
  return Datetime(date: date, time: _parseClock(timeTok, onError));
}

DatePart _parseDatePart(String tok, ParseError onError) {
  if (tok.startsWith('mo')) {
    final m = _monthRe.firstMatch(tok);
    if (m == null) throw _ParseException(onError);
    final offset = m.group(1) == null ? 0 : int.parse(m.group(1)!);
    final dom = int.parse(m.group(2)!);
    if (dom < 1 || dom > 31) throw _ParseException(ParseError.invalidDate);
    return MonthDate(offset, dom);
  }
  if (tok.startsWith('w')) {
    final m = _weekRe.firstMatch(tok);
    if (m == null) throw _ParseException(onError);
    final offset = m.group(1) == null ? 0 : int.parse(m.group(1)!);
    return WeekDate(offset, _weekdays[m.group(2)!]!);
  }
  if (tok.startsWith('t')) {
    final m = _todayRe.firstMatch(tok);
    if (m == null) throw _ParseException(onError);
    final offset = m.group(1) == null ? 0 : int.parse(m.group(1)!);
    return TodayDate(offset);
  }
  return _parseAbsolute(tok, onError);
}

AbsoluteDate _parseAbsolute(String tok, ParseError onError) {
  final m = _absRe.firstMatch(tok);
  if (m == null) throw _ParseException(onError);
  final year = m.group(1) == null ? null : int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final day = int.parse(m.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    throw _ParseException(ParseError.invalidDate);
  }
  return AbsoluteDate(year: year, month: month, day: day);
}

ClockTime _parseClock(String tok, ParseError onError) {
  final m = _clockRe.firstMatch(tok);
  if (m == null) throw _ParseException(onError);
  final h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (h < 0 || h > 23 || min < 0 || min > 59) {
    throw _ParseException(ParseError.invalidClock);
  }
  return ClockTime(h, min);
}

EndpointSpec _parseEndpoint(String tok) {
  if (tok.isEmpty) throw _ParseException(ParseError.malformedEndpoint);
  final c = tok[0];
  if (c == '+' || c == '-') {
    return DurationEndpoint(_parseDeltas(tok, ParseError.malformedEndpoint));
  }
  return DatetimeEndpoint(_parseDatetime(tok, ParseError.malformedEndpoint));
}

List<Delta> _parseDeltas(String body, ParseError onError) {
  final matches = _deltaRe.allMatches(body).toList();
  final consumed = matches.map((m) => m.group(0)!).join();
  if (matches.isEmpty || consumed != body) {
    throw _ParseException(onError);
  }
  return [
    for (final m in matches)
      Delta(int.parse(m.group(1)!), switch (m.group(2)!) {
        'd' => TimeUnit.day,
        'h' => TimeUnit.hour,
        _ => TimeUnit.minute,
      }),
  ];
}
```

- [ ] **Step 4: Verify the new source file analyzes clean**

Run: `dart analyze lib/src/parser.dart`
Expected: "No issues found!" — `parser.dart` imports only the migrated `ast.dart` + `types.dart`.

Note: `resolver.dart`/`facade.dart` are still v1, so the package does not compile end-to-end and `test/parser_test.dart` first runs green at Task 5. Do not run `dart test` here.

- [ ] **Step 5: Commit**

```bash
git add lib/src/parser.dart test/parser_test.dart
git commit -m "feat(parser): v2 document split, date_part/time_part, unified endpoint"
```

---

## Task 4: Rewrite the resolver (`resolver.dart`)

**Files:**
- Modify: `lib/src/resolver.dart`
- Test: `test/resolver_test.dart`

- [ ] **Step 1: Replace `test/resolver_test.dart` with the v2 failing test**

```dart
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
        ev(const Datetime(date: WeekDate(0, Weekday.fri), time: ClockTime(19, 0))),
        now,
      );
      expect(e.start, DateTime(2026, 3, 13, 19, 0));
    });
    test('w+3.thu all-day', () {
      final e = resolve(ev(const Datetime(date: WeekDate(3, Weekday.thu))), now);
      expect(e.start, DateTime(2026, 4, 2));
      expect(e.isAllDay, isTrue);
    });
    test('w+1.mon', () {
      final e = resolve(ev(const Datetime(date: WeekDate(1, Weekday.mon))), now);
      expect(e.start, DateTime(2026, 3, 16));
    });
    test('past weekday (w.mon while Tue) computed as-is, no correction', () {
      final e = resolve(ev(const Datetime(date: WeekDate(0, Weekday.mon))), now);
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
    test('year carry across December (mo+10.15 from March -> Jan next year)', () {
      final e = resolve(ev(const Datetime(date: MonthDate(10, 15))), now);
      expect(e.start, DateTime(2027, 1, 15));
    });
  });

  group('relative time (n)', () {
    test('n+1h is from-now', () {
      final e = resolve(
        ev(const Datetime(date: TodayDate(0), time: RelativeTime([Delta(1, TimeUnit.hour)]))),
        now,
      );
      expect(e.start, DateTime(2026, 3, 10, 10, 0));
      expect(e.isAllDay, isFalse);
    });
    test('n+1d1h carries past midnight', () {
      final e = resolve(
        ev(const Datetime(
          date: TodayDate(0),
          time: RelativeTime([Delta(1, TimeUnit.day), Delta(1, TimeUnit.hour)]),
        )),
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
            Datetime(date: AbsoluteDate(month: 1, day: 2), time: ClockTime(18, 0)),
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `dart analyze test/resolver_test.dart`
Expected: FAIL — `resolve` still references old AST node types (`TodayAnchor` etc.).

- [ ] **Step 3: Rewrite `lib/src/resolver.dart`**

```dart
import 'ast.dart';
import 'types.dart';

/// Stage 2: resolve a [DewbeadAst] against [now] into a [ParsedEvent].
///
/// [now] is a local wall-clock; results are local [DateTime]s in NOW's zone
/// (never UTC). [sourceText], when supplied, enables the
/// [ReviewFlag.inferredTitle] check.
ParsedEvent resolve(DewbeadAst ast, DateTime now, {String? sourceText}) {
  final r = _resolveDatetime(ast.when, now);

  DateTime? start;
  DateTime? end;
  var inferredDate = r.inferredDate;
  if (ast.type == DewbeadType.todo) {
    end = r.dt; // deadline routed to end; start stays null
  } else {
    start = r.dt;
    if (ast.endpoint != null) {
      final er = _resolveEndpoint(ast.endpoint!, start, now);
      end = er.dt;
      inferredDate = inferredDate || er.inferredDate;
    }
  }

  final review = <ReviewFlag>{};
  if (ast.title == null || ast.title!.isEmpty) {
    review.add(ReviewFlag.partialInfo);
  }
  if (inferredDate) review.add(ReviewFlag.inferredDate);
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

/// Resolves a [Datetime]. [absRef] is the reference instant for absolute
/// `MM-DD` year inference (defaults to today 00:00; endpoints pass `start`).
_Resolved _resolveDatetime(Datetime when, DateTime now, {DateTime? absRef}) {
  // Relative time is from-now and ignores the date_part (parser guarantees t0).
  final time = when.time;
  if (time is RelativeTime) {
    return (dt: now.add(_sumDeltas(time.deltas)), isAllDay: false, inferredDate: false);
  }

  final d = _resolveDatePart(when.date, now, absRef ?? _today(now));
  if (time is ClockTime) {
    return (
      dt: DateTime(d.date.year, d.date.month, d.date.day, time.hour, time.minute),
      isAllDay: false,
      inferredDate: d.inferredDate,
    );
  }
  return (dt: d.date, isAllDay: true, inferredDate: d.inferredDate);
}

typedef _ResolvedDate = ({DateTime date, bool inferredDate});

_ResolvedDate _resolveDatePart(DatePart part, DateTime now, DateTime absRef) {
  switch (part) {
    case TodayDate p:
      final base = _today(now);
      return (
        date: DateTime(base.year, base.month, base.day + p.offset),
        inferredDate: false,
      );
    case WeekDate p:
      final base = _today(now);
      final shifted = DateTime(base.year, base.month, base.day + p.offset * 7);
      final monday = DateTime(
        shifted.year,
        shifted.month,
        shifted.day - (shifted.weekday - 1),
      );
      final targetIso = p.weekday.index + 1; // Mon=1..Sun=7
      return (
        date: DateTime(monday.year, monday.month, monday.day + (targetIso - 1)),
        inferredDate: false,
      );
    case MonthDate p:
      final zeroBased = (now.month - 1) + p.offset;
      final year = now.year + _floorDiv(zeroBased, 12);
      final month = _mod(zeroBased, 12) + 1;
      final lastDay = DateTime(year, month + 1, 0).day;
      final clamped = p.dom > lastDay;
      return (
        date: DateTime(year, month, clamped ? lastDay : p.dom),
        inferredDate: clamped,
      );
    case AbsoluteDate p:
      if (p.year != null) {
        return (date: DateTime(p.year!, p.month, p.day), inferredDate: false);
      }
      var year = absRef.year;
      var candidate = DateTime(year, p.month, p.day);
      if (candidate.isBefore(absRef)) {
        year += 1;
        candidate = DateTime(year, p.month, p.day);
      }
      return (date: candidate, inferredDate: true);
  }
}

_Resolved _resolveEndpoint(EndpointSpec ep, DateTime start, DateTime now) {
  switch (ep) {
    case DurationEndpoint d:
      return (dt: start.add(_sumDeltas(d.deltas)), isAllDay: false, inferredDate: false);
    case DatetimeEndpoint d:
      // Absolute MM-DD end year is inferred from START, not NOW (§7).
      return _resolveDatetime(d.datetime, now, absRef: start);
  }
}

DateTime _today(DateTime now) => DateTime(now.year, now.month, now.day);

int _floorDiv(int a, int b) => (a - (((a % b) + b) % b)) ~/ b;
int _mod(int a, int b) => ((a % b) + b) % b;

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

// Strips whitespace + Unicode punctuation/symbols, lowercases. Aggressiveness
// (jamo, lookalikes) is an open spec §10 tuning item.
final _stripRe = RegExp(r'[\s\p{P}\p{S}]+', unicode: true);

String _normalizeTitle(String s) => s.replaceAll(_stripRe, '').toLowerCase();

bool _isInferredTitle(String? title, String sourceText) {
  if (title == null || title.isEmpty) return false; // covered by partialInfo
  final t = _normalizeTitle(title);
  if (t.isEmpty) return false; // title was all punctuation -> cannot judge
  return !_normalizeTitle(sourceText).contains(t);
}
```

- [ ] **Step 4: Verify the new source file analyzes clean**

Run: `dart analyze lib/src/resolver.dart`
Expected: "No issues found!" — `resolver.dart` imports only the migrated `ast.dart` + `types.dart`.

Note: `facade.dart` is still v1, so the package does not compile end-to-end and `test/resolver_test.dart` first runs green at Task 5. Do not run `dart test` here.

- [ ] **Step 5: Commit**

```bash
git add lib/src/resolver.dart test/resolver_test.dart
git commit -m "feat(resolver): v2 absolutization for t/w/mo, relative time, unified endpoint"
```

---

## Task 5: Rewrite the facade + run the full suite (`facade.dart`)

**Files:**
- Modify: `lib/src/facade.dart`
- Test: `test/facade_test.dart`

- [ ] **Step 1: Replace `test/facade_test.dart` with the v2 failing test**

```dart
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `dart analyze test/facade_test.dart`
Expected: FAIL — `parseDewbead` still returns old `ParseResult = Result<ParsedEvent>`; `r.events`/`r.errors` undefined.

- [ ] **Step 3: Rewrite `lib/src/facade.dart`**

```dart
import 'parser.dart';
import 'resolver.dart';
import 'types.dart';

/// Parse and resolve a dewbead document in one call.
///
/// Runs stage-1 [parse] (splitting on `;;`), then stage-2 [resolve] on each
/// parsed record with [now] and the optional [sourceText]. Returns a
/// [ParseResult] partitioned into successfully resolved [ParseResult.events]
/// and per-record [ParseResult.errors]. A document of `N` yields both empty.
ParseResult parseDewbead(String document, DateTime now, {String? sourceText}) {
  final parsed = parse(document);
  return ParseResult(
    events: [
      for (final ast in parsed.asts) resolve(ast, now, sourceText: sourceText),
    ],
    errors: parsed.errors,
  );
}
```

- [ ] **Step 4: Run the WHOLE suite — the package now compiles end-to-end**

Run: `dart test`
Expected: PASS — all of `types_test`, `ast_test`, `parser_test`, `resolver_test`, `facade_test` green. (`golden_test` is still v1 and will FAIL here; it is rewritten in Task 6. If `golden_test` failures are noisy, scope this run with `dart test test/types_test.dart test/ast_test.dart test/parser_test.dart test/resolver_test.dart test/facade_test.dart` and expect all PASS.)

- [ ] **Step 5: Verify static analysis is clean**

Run: `dart analyze lib`
Expected: "No issues found!"

- [ ] **Step 6: Commit**

```bash
git add lib/src/facade.dart test/facade_test.dart
git commit -m "feat(facade): v2 parseDewbead returns partitioned ParseResult"
```

---

## Task 6: Golden tests from v2 §9 (`golden_test.dart`)

**Files:**
- Modify: `test/golden_test.dart`

- [ ] **Step 1: Replace `test/golden_test.dart` with the v2 §9 examples**

```dart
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
```

- [ ] **Step 2: Run the full suite**

Run: `dart test`
Expected: PASS — every test file green, including golden.

- [ ] **Step 3: Commit**

```bash
git add test/golden_test.dart
git commit -m "test(golden): v2 §9 examples + multi-record + N"
```

---

## Task 7: Version bump, changelog, docs, example

**Files:**
- Modify: `pubspec.yaml`
- Modify: `CHANGELOG.md`
- Modify: `README.md`
- Modify: `example/dewbead_example.dart`

- [ ] **Step 1: Bump the version in `pubspec.yaml`**

Change line `version: 0.1.0` to:

```yaml
version: 0.2.0
```

- [ ] **Step 2: Prepend a 0.2.0 entry to `CHANGELOG.md`**

The file should read:

```markdown
## 0.2.0

- Rewrite to the dewbead v2 format. **Breaking.**
  - datetime split into `date_part` + optional `/time_part`.
  - Anchors carry their unit: `t` (day), `w` (week, weekday required),
    `mo` (month, day required); ISO absolute dates unchanged.
  - `n` is now a relative `/time_part` (from-now), valid only on `t` at offset 0.
  - Endpoints unified to `duration | datetime`; clock-only inheritance and the
    midnight-rollover correction are removed (end dates are always explicit).
  - Multi-record documents via `;;`.
  - `parseDewbead` now returns a partitioned `ParseResult { events, errors }`;
    `Result`/`Ok`/`Err` are removed in favor of `RecordError`.
  - `DewbeadType.none` and the unused model-owned `ReviewFlag`s
    (`vague_time`, `unclear_context`, `multiple_candidates`) are removed.
  - No past-time correction for `w`/`mo` anchors.

## 0.1.0

- Initial dewbead v1 parser
```

- [ ] **Step 3: Rewrite `README.md`**

```markdown
# dewbead

Pure-Dart parser for `dewbead` lines — the single-line output format of the
`dewdrop` schedule-extraction model. Turns a document into structured
`ParsedEvent`s. No runtime dependencies.

## Design: two stages, NOW isolated

The model never knows the current time, and neither does the parser's stage 1:

- `parse(String document)` — pure syntax, **never touches NOW**. Splits on `;;`
  and returns `({List<DewbeadAst> asts, List<RecordError> errors})`.
- `resolve(DewbeadAst, DateTime now, {String? sourceText}) -> ParsedEvent` —
  the only place NOW is used (day/week/month math, carry, year inference,
  endpoint computation, review flags).
- `parseDewbead(String document, DateTime now, {String? sourceText}) ->
  ParseResult` — runs both, returning `{ events, errors }`.

Parsing never throws: per-record failures come back as `RecordError(reason,
rawInput)` in `ParseResult.errors`, while the records that parsed are in
`ParseResult.events`.

## Grammar (summary)

```
document   = "N" | record {";;" record}
record     = type datetime ["~" endpoint] ["@" location] ">" title
type       = "E" (event) | "T" (todo)
datetime   = date_part ["/" time_part]    // "/" present => has a time
date_part  = "t" [±N]                      // today + N days
           | "w" [±N] "." weekday          // week ±N, weekday required
           | "mo" [±N] "." dom             // month ±N, day required
           | (yyyy-)mm-dd                  // ISO absolute
time_part  = hh:mm                         // absolute clock
           | "n" {±N(d|h|m)}               // from NOW (t offset 0 only)
endpoint   = "+"… duration | datetime      // "~" is event-only
```

- All-day when there is no `/time_part`.
- Anchor is the unit: `t+1` = 1 day, `w+1` = 1 week, `mo+1` = 1 month.
- Week = Monday start (ISO-8601).
- Endpoints are `duration` (`~+90m`) or a full `datetime` with an explicit date
  (`~t+2/02:00`). There is no clock-only inheritance and no midnight-rollover
  correction — cross-day ranges name their end date.
- No past-time correction: `w.mon`/`mo.5` resolve as-is even if already past.
  Absolute `MM-DD` still infers a year (rolls forward if past).

## Usage

```dart
import 'package:dewbead/dewbead.dart';

void main() {
  // Fixed `now` here for deterministic output; in your app pass DateTime.now().
  final now = DateTime(2026, 3, 10, 9, 0); // Tuesday, local
  final result = parseDewbead('Et+1/15:00~+1h@회의실>스탠드업;;Tw.fri>보고서', now);

  for (final e in result.events) {
    print('${e.type} ${e.title} ${e.start ?? e.end}');
  }
  // event 스탠드업 2026-03-11 15:00:00.000
  // todo 보고서 2026-03-13 00:00:00.000

  for (final err in result.errors) {
    print('parse failed: ${err.reason} on "${err.rawInput}"');
  }
}
```

## Time zones

`start`/`end` are naive local `DateTime`s carrying the wall-clock in NOW's
zone. The library never converts to UTC, so `toIso8601String()` never emits
`Z`. If you need an explicit zone, apply it at your app boundary.

## Review flags

`resolve` attaches code-owned hints to each event:

- `partialInfo` — empty title.
- `inferredDate` — a year was filled into an `MM-DD`, or an `mo` day was clamped
  to the month's last day.
- `inferredTitle` — the (normalized) title is absent from the supplied
  `sourceText`. Held when `sourceText` is omitted.

## Known limitations

- No per-month day/leap validation at parse time: `02-30` rolls over via
  `DateTime` normalization (→ `03-02`). `mo` anchors clamp to month-end instead.
- `inferredTitle` normalization aggressiveness is still being tuned.

See `dewbead-v2.md` for the full format specification. The legacy v1 format is
documented in `dewbead-v1.md` and is available in the 0.1.0 release.
```

- [ ] **Step 4: Rewrite `example/dewbead_example.dart`**

```dart
import 'package:dewbead/dewbead.dart';

void main() {
  final now = DateTime.now();
  const document =
      'Et+1/15:00~+1h@회의실>스탠드업;;Tw.fri>보고서;;Tmo+1.17>정기검진;;쓰레기';

  final result = parseDewbead(document, now);

  print('events:');
  for (final e in result.events) {
    print('  $e');
  }
  print('errors:');
  for (final err in result.errors) {
    print('  $err');
  }
}
```

- [ ] **Step 5: Verify analyze + tests + example all pass**

Run: `dart analyze`
Expected: "No issues found!"

Run: `dart test`
Expected: PASS — all files green.

Run: `dart run example/dewbead_example.dart`
Expected: prints an `events:` block with 3 ParsedEvents and an `errors:` block with one `RecordError(notADewbead, "쓰레기")` (no exceptions).

- [ ] **Step 6: Commit**

```bash
git add pubspec.yaml CHANGELOG.md README.md example/dewbead_example.dart
git commit -m "chore: bump to 0.2.0, v2 docs/example/changelog"
```

---

## Task 8: Final verification

**Files:** none (verification only)

- [ ] **Step 1: Format check**

Run: `dart format --output=none --set-exit-if-changed .`
Expected: exit 0 (no files need formatting). If it reports changes, run `dart format .`, review the diff, and amend the relevant commit.

- [ ] **Step 2: Full analyze**

Run: `dart analyze`
Expected: "No issues found!"

- [ ] **Step 3: Full test run**

Run: `dart test`
Expected: All tests pass. Confirm count covers types, ast, parser, resolver, facade, golden.

- [ ] **Step 4: Confirm no lingering v1 identifiers**

Run: `grep -rEn 'TodayAnchor|NowAnchor|ClockEndpoint|AbsoluteEndpoint|DateUnit|DewbeadType\.none|class Clock\b|Ok<|Err<|AstResult|ReviewFlag\.(vagueTime|unclearContext|multipleCandidates)' lib test example`
Expected: no matches.

- [ ] **Step 5: Confirm the v1 spec is preserved**

Run: `test -f dewbead-v1.md && echo present`
Expected: `present` (the v1 spec doc is intentionally kept for reference).

---

## Self-Review Notes (plan author)

**Spec coverage check (against `dewbead-v2.md`):**
- §2/§3 datetime date_part/time_part split → Tasks 2–4, parser `_parseDatetime`.
- §4 anchors-as-unit (t/w/mo), offset-0 elision, cross-point ban (w.17/mo.fri) → Task 3 regex + Task 3 tests.
- §4 relative `n` only on t0 → Task 3 guard + tests.
- §5 endpoint `duration|datetime`, no clock inheritance / no midnight correction → Tasks 2–4.
- §6 all-day = no `/time_part` → Task 4 resolver.
- §7 absolutization (t/w/mo, MM-DD year infer, mo month-end clamp, endpoint year from start) → Task 4.
- §7 Todo routing to end → Task 4.
- §8 code-only flags (partialInfo/inferredDate/inferredTitle), model flags dropped → Tasks 1, 4.
- §9 examples + partial failure + N → Task 6 golden, Task 3/5 tests.
- §10 no past correction for w/mo → Task 4 tests.
- Multi-record `;;` + partitioned result → Tasks 1, 3, 5.
- Version 0.2.0 + docs → Task 7.

**Type consistency check:** `parse` returns `({List<DewbeadAst> asts, List<RecordError> errors})` everywhere (Tasks 3, 5). `ParseResult { events, errors }` and `RecordError(reason, rawInput)` consistent across Tasks 1, 5, 6, 7. AST node names (`TodayDate`, `WeekDate`, `MonthDate`, `AbsoluteDate`, `ClockTime`, `RelativeTime`, `Datetime`, `DurationEndpoint`, `DatetimeEndpoint`) consistent across Tasks 2, 3, 4, 6.

**Placeholder scan:** none — every code step contains full source.
