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
    return (
      dt: now.add(_sumDeltas(time.deltas)),
      isAllDay: false,
      inferredDate: false,
    );
  }

  final d = _resolveDatePart(when.date, now, absRef ?? _today(now));
  if (time is ClockTime) {
    return (
      dt: DateTime(
        d.date.year,
        d.date.month,
        d.date.day,
        time.hour,
        time.minute,
      ),
      isAllDay: false,
      inferredDate: d.inferredDate,
    );
  }
  return (dt: d.date, isAllDay: true, inferredDate: d.inferredDate);
}

typedef _ResolvedDate = ({DateTime date, bool inferredDate});

/// Resolves a [DatePart] to a calendar date. Only [AbsoluteDate] consults
/// [absRef] (for MM-DD year inference); the other parts use [now] directly.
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
      // An out-of-range day (e.g. 02-30, 04-31) is NOT clamped here — DateTime
      // normalization rolls it over (Feb 30 -> Mar 2), unlike MonthDate above
      // which clamps to month-end. This is a documented limitation (spec §7).
      if (p.year != null) {
        return (date: DateTime(p.year!, p.month, p.day), inferredDate: false);
      }
      // absRef may carry a clock (endpoints pass `start`); comparing the
      // date-only candidate against it is intentional — on the same calendar
      // day with a non-zero start time, candidate (00:00) is treated as before.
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
      return (
        dt: start.add(_sumDeltas(d.deltas)),
        isAllDay: false,
        inferredDate: false,
      );
    case DatetimeEndpoint d:
      // Absolute MM-DD end year is inferred from START, not NOW (§7).
      return _resolveDatetime(d.datetime, now, absRef: start);
  }
}

DateTime _today(DateTime now) => DateTime(now.year, now.month, now.day);

// Floored division + matching modulo (not Dart's truncating `~/`): needed so a
// negative month offset (e.g. mo-1 from January) carries the year correctly.
// Dart truncates toward zero ((-1) ~/ 12 == 0); month carry needs floor (-1).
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
