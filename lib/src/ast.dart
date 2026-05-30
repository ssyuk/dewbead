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

/// `n ±N…` — added to NOW. The parser guarantees the owning date_part is
/// `TodayDate(0)` when the time is a [RelativeTime]; the AST does not re-check.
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
final class Datetime {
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
///
/// Equality is not overridden; instances are compared by identity. Tests assert
/// on individual fields (or resolve to a [ParsedEvent]) rather than by value.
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
