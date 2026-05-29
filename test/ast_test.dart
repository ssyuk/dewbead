import 'package:dewbead/dewbead.dart';
import 'package:test/test.dart';

void main() {
  test('Clock equality', () {
    expect(const Clock(15, 0), equals(const Clock(15, 0)));
    expect(const Clock(15, 0), isNot(equals(const Clock(15, 1))));
  });

  test('Delta equality', () {
    expect(
      const Delta(85, TimeUnit.minute),
      equals(const Delta(85, TimeUnit.minute)),
    );
    expect(
      const Delta(1, TimeUnit.day),
      isNot(equals(const Delta(1, TimeUnit.hour))),
    );
  });

  test('DewbeadAst holds anchor + endpoint', () {
    const a = DewbeadAst(
      type: DewbeadType.event,
      when: TodayAnchor(
        offset: 1,
        offsetUnit: DateUnit.day,
        clock: Clock(15, 0),
      ),
      endpoint: DurationEndpoint([Delta(1, TimeUnit.hour)]),
      title: '회의',
    );
    expect(a.type, DewbeadType.event);
    expect(a.when, isA<TodayAnchor>());
    expect(a.endpoint, isA<DurationEndpoint>());
  });

  test('AstResult typedef usable', () {
    const AstResult r = Ok(DewbeadAst(type: DewbeadType.none));
    expect(r, isA<Ok<DewbeadAst>>());
  });
}
