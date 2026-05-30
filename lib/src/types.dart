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
