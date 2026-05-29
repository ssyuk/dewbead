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
    return Ok(
      DewbeadAst(
        type: type,
        when: when,
        endpoint: endpoint,
        location: location,
        title: title,
      ),
    );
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
  r'(?:([+-]\d{1,9})([dw]))?'
  r'(?:\.(mon|tue|wed|thu|fri|sat|sun))?'
  r'(?:(\d{1,2}):(\d{2}))?$',
);

final _absRe = RegExp(
  r'^(?:(\d{4})-)?(\d{2})-(\d{2})'
  r'(?:[ ](\d{1,2}):(\d{2}))?$',
);

final _deltaRe = RegExp(r'([+-]?\d{1,9})([dhm])');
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
    offset: offset,
    offsetUnit: unit,
    weekday: weekday,
    clock: clock,
  );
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
      _clock(int.parse(cm.group(1)!), int.parse(cm.group(2)!)),
    );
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
      Delta(int.parse(m.group(1)!), switch (m.group(2)!) {
        'd' => TimeUnit.day,
        'h' => TimeUnit.hour,
        _ => TimeUnit.minute,
      }),
  ];
}

Clock _clock(int h, int m) {
  if (h < 0 || h > 23 || m < 0 || m > 59) {
    throw _ParseException(ParseError.invalidClock);
  }
  return Clock(h, m);
}
