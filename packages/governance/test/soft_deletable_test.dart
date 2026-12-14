// الحذف المنطقي — القاعدة 2.
import 'package:governance/governance.dart';
import 'package:test/test.dart';

class _Doc extends SoftDeletable {
  final String id;
  @override
  final SoftDeleteState deletion;
  _Doc(this.id, this.deletion);
}

void main() {
  test('حالة الحذف الفارغة = غير محذوف', () {
    final d = _Doc('d-1', const SoftDeleteState());
    expect(d.isDeleted, isFalse);
  });

  test('الحذف المنطقي يسجل المنفذ والسبب والوقت', () {
    final d = _Doc(
      'd-1',
      SoftDeleteState.deleted(
        deletedAt: DateTime.utc(2026, 12, 6),
        deletedBy: 'manager-1',
        deletedReason: 'إلغاء فاتورة بخطأ إدخال',
      ),
    );
    expect(d.isDeleted, isTrue);
    expect(d.deletion.deletedBy, 'manager-1');
    expect(d.deletion.deletedReason, contains('إلغاء'));
  });

  test('DeletedEntityException يرفض التعامل مع محذوف', () {
    final ex = DeletedEntityException('invoice', 'inv-1', 'ملغاة');
    expect(ex.toString(), contains('inv-1'));
    expect(ex.toString(), contains('منطقياً'));
  });
}
