// Maker-Checker: المُقرِّر لا يساوي الصانع.
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  test('اعتماد ذاتي → SelfApprovalException', () {
    expect(
      () => MakerChecker.requireApproverDifferentFromMaker(
        makerId: 'user-1',
        approverId: 'user-1',
        context: 'اعتماد طلب شراء',
      ),
      throwsA(isA<SelfApprovalException>()),
    );
  });

  test('معتمِر مختلف عن الصانع مقبول', () {
    expect(
      () => MakerChecker.requireApproverDifferentFromMaker(
        makerId: 'user-1',
        approverId: 'user-2',
        context: 'اعتماد طلب شراء',
      ),
      returnsNormally,
    );
  });
}
