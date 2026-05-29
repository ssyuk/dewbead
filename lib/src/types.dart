/// What a dewbead line represents.
enum DewbeadType {
  /// A timed/dated event the user attends.
  event,

  /// A deadline-style item; its time is the due date.
  todo,

  /// An explicit "not a schedule item" line (the `N` token).
  none,
}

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
      // length guard + containsAll == order-independent Set equality (no package:collection)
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
