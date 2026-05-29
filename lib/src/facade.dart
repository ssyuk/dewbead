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
