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
final class DewbeadAst {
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
