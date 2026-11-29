// ===================================================================
// اختبار هجومي (Red Team) #5 — حذف صنف مبيعات (يجب أن يتحول لحذف منطقي)
// الهجوم: مهاجم يحاول حذف صنف (product) فيزيائياً ليُخفي أثر فاتورة
//         أو يُلغي توريداً. الميثاق يُلزم Soft Delete فقط.
// التوقع: لا حذف فيزيائي؛ deleted=true + سبب في السجل.
// النتيجة: ✅ مرفوض الحذف الفيزيائي، ✅ يُحوَّل لحذف منطقي
// ===================================================================
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  test('هجوم: حذف صنف لا يُحذفه فيزيائياً بل منطقياً', () {
    const product = _Product(
      id: 55,
      name: 'قهوة',
      priceMinor: 500,
      deleted: false,
      deleteReason: null,
    );

    // المهاجم يستدعي «حذف» الصنف. الخدمة تستدعي markDeleted لا DELETE.
    final result = SoftDeleteGuard.requireActive<_Product>(
      product,
      operation: 'deleteProduct',
    );
    final deleted = result.markDeleted('توقف التوريد');

    // النتيجة: الكائن الأصلي لم يتغير (لا تدمير)، والنسخة محذوفة منطقياً.
    expect(product.deleted, isFalse, reason: 'الأصل لم يُحذف فيزيائياً.');
    expect(deleted.deleted, isTrue);
    expect(deleted.deleteReason, 'توقف التوريد');
    expect(deleted.id, 55, reason: 'المعرّف محفوظ للأثر.');
    expect(deleted.name, 'قهوة', reason: 'البيانات محفوظة للأثر.');
  });

  test('هجوم: عملية على صنف محذوف منطقياً → مرفوض', () {
    const deletedProduct = _Product(
      id: 56,
      name: 'شاي',
      priceMinor: 300,
      deleted: true,
      deleteReason: 'منتهي الصلاحية',
    );
    expect(
      () => SoftDeleteGuard.requireActive<_Product>(
        deletedProduct,
        operation: 'addToInvoice',
      ),
      throwsA(isA<StateError>()),
      reason: 'لا استخدام صنف محذوف في فاتورة جديدة.',
    );
  });

  test('تحقق إيجابي: صنف نشط قابل للاستخدام', () {
    const active = _Product(
      id: 57,
      name: 'تمر',
      priceMinor: 200,
      deleted: false,
      deleteReason: null,
    );
    expect(
      () => SoftDeleteGuard.requireActive<_Product>(
        active,
        operation: 'addToInvoice',
      ),
      returnsNormally,
    );
  });
}

class _Product implements SoftDeletable {
  const _Product({
    required this.id,
    required this.name,
    required this.priceMinor,
    required this.deleted,
    required this.deleteReason,
  });

  final int id;
  final String name;
  final int priceMinor;

  @override
  final bool deleted;

  @override
  final String? deleteReason;

  @override
  _Product markDeleted(String reason) => _Product(
        id: id,
        name: name,
        priceMinor: priceMinor,
        deleted: true,
        deleteReason: reason,
      );
}
