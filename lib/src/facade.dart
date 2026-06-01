import 'parser.dart';
import 'resolver.dart';
import 'types.dart';

/// Parse and resolve a dewbead document in one call.
///
/// Runs stage-1 [parse] (splitting on `;;`), then stage-2 [resolve] on each
/// parsed record with [now] and the optional [sourceText]. Returns a
/// [ParseResult] partitioned into successfully resolved [ParseResult.events]
/// and per-record [ParseResult.errors]. A document of exactly `N`, or a
/// blank/whitespace document, yields both lists empty (nothing to schedule is
/// not a parse error).
ParseResult parseDewbead(String document, DateTime now, {String? sourceText}) {
  final parsed = parse(document);
  return ParseResult(
    events: [
      for (final ast in parsed.asts) resolve(ast, now, sourceText: sourceText),
    ],
    errors: parsed.errors,
  );
}
