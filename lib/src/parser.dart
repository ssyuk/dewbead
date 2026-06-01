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
  // Empty input is "nothing to schedule," not a parse failure — same result as
  // `N`. A failure means we tried to parse a record and it was malformed.
  if (s.isEmpty || s == 'N') return (asts: const [], errors: const []);

  final asts = <DewbeadAst>[];
  final errors = <RecordError>[];
  for (final raw in s.split(';;')) {
    final seg = raw.trim();
    if (seg.isEmpty) continue; // empty segment (trailing/`;;;;`) is skipped, not an error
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
  // Callers pass non-empty, trimmed segments (empty segments are skipped).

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
  final parts = meta.split('~');
  if (parts.length > 2) throw _ParseException(ParseError.multipleEndpoints);
  if (parts.length == 2 && type == DewbeadType.todo) {
    throw _ParseException(ParseError.todoWithEndpoint);
  }

  final when = _parseDatetime(parts[0], ParseError.malformedDatetime);
  final endpoint = parts.length == 2 ? _parseEndpoint(parts[1]) : null;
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
