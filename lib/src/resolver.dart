import 'ast.dart';
import 'types.dart';

/// Stage 2: resolve a [DewbeadAst] against [now] into a [ParsedEvent].
///
/// [now] is a local wall-clock; results are local [DateTime]s in NOW's zone
/// (never UTC). [sourceText], when supplied, is the original natural-language
/// text and enables the [ReviewFlag.inferredTitle] check.
/// Total over any AST produced by [parse]: an [DewbeadType.event] or
/// [DewbeadType.todo] AST from the parser always carries a non-null
/// [DewbeadAst.when], so resolution never fails.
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
    // null offsetUnit defaults to day; the parser always sets both together.
    final days = a.offsetUnit == DateUnit.week ? a.offset! * 7 : a.offset!;
    date = DateTime(date.year, date.month, date.day + days);
  }
  if (a.weekday != null) {
    // Dart DateTime.weekday: Mon=1..Sun=7 (ISO).
    final monday = DateTime(
      date.year,
      date.month,
      date.day - (date.weekday - 1),
    );
    final targetIso = a.weekday!.index + 1;
    date = DateTime(monday.year, monday.month, monday.day + (targetIso - 1));
  }
  if (a.clock != null) {
    return (
      dt: DateTime(
        date.year,
        date.month,
        date.day,
        a.clock!.hour,
        a.clock!.minute,
      ),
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
        start.year,
        start.month,
        start.day,
        c.clock.hour,
        c.clock.minute,
      );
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
// aggressiveness (jamo, lookalikes) is an open spec §11 tuning item.
final _stripRe = RegExp(r'[\s\p{P}\p{S}]+', unicode: true);

String _normalizeTitle(String s) => s.replaceAll(_stripRe, '').toLowerCase();

bool _isInferredTitle(String? title, String sourceText) {
  if (title == null || title.isEmpty) return false; // covered by partialInfo
  final t = _normalizeTitle(title);
  if (t.isEmpty) return false; // title was all punctuation → cannot judge
  return !_normalizeTitle(sourceText).contains(t);
}
