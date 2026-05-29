/// Parse `dewdrop` output lines (dewbead) into structured calendar events.
///
/// Two stages keep NOW isolated: [parse] (NOW-free syntax) and [resolve]
/// (NOW-based absolutization). [parseDewbead] runs both.
library;

export 'src/ast.dart';
export 'src/facade.dart';
export 'src/parser.dart';
export 'src/resolver.dart';
export 'src/types.dart';
