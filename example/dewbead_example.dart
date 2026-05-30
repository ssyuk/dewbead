import 'package:dewbead/dewbead.dart';

void main() {
  final now = DateTime.now();
  const document =
      'Et+1/15:00~+1h@회의실>스탠드업;;Tw.fri>보고서;;Tmo+1.17>정기검진;;쓰레기';

  final result = parseDewbead(document, now);

  print('events:');
  for (final e in result.events) {
    print('  $e');
  }
  print('errors:');
  for (final err in result.errors) {
    print('  $err');
  }
}
