/// كيان العميل — المخرج 1 من بطاقة T8 (نمط المورد في T7).
///
/// مندمج من فرع c08-sales-customers-loyalty مع التكييف على اصطلاح main
/// الأحدث (Last-Write-Wins): حساب الذمة `accounts-receivable-<id>` كما
/// يقيد sellCredit/paySalesInvoice في sales_cash.dart.
///
/// حذف منطقي حصراً (`SoftDeletable`)، وعملة تعاقدية واحدة تفرض نفسها على كل
/// مستنداته، وحد ائتماني بالوحدة الصغرى (0 = لا سماح آجل). القراءة تطبق
/// الحذف المنطقي كما تكتبه (نمط م1).
library;

import 'package:governance/governance.dart';

/// كيان العميل — غير قابل للتعديل بعد البناء، والتحديثات بنسخة جديدة.
/// حد الائتمان بمعامل Object? وبوابة بناء زمنية (نمط د1): العشري يرمي فوراً.
class Customer {
  final String id;
  final String name;
  final String currency;
  final int creditLimitMinor;
  final String? phone;
  final DateTime createdAt;
  final SoftDeleteState deletion;

  Customer({
    required this.id,
    required this.name,
    required this.currency,
    required Object? creditLimitMinor,
    required this.createdAt,
    this.phone,
    this.deletion = const SoftDeleteState(),
  })  : creditLimitMinor =
            IntAudit.requireIntMoney(creditLimitMinor, name: 'creditLimitMinor') {
    if (id.trim().isEmpty) throw ArgumentError('معرّف العميل إلزامي');
    if (name.trim().isEmpty) throw ArgumentError('اسم العميل إلزامي — الاسم الفارغ مرفوض');
    if (currency.trim().isEmpty) throw ArgumentError('العملة التعاقدية إلزامية');
    if (createdAt.isAfter(DateTime.now().toUtc().add(const Duration(minutes: 1)))) {
      throw ArgumentError('تاريخ الإنشاء لا يكون مستقبلياً');
    }
  }

  bool get isDeleted => deletion.isDeleted;

  /// الحساب المحاسبي للذمة — نفس مسار sellCredit/paySalesInvoice في main.
  String get account => 'accounts-receivable-$id';

  Customer withCreditLimit(Object? newLimitMinor) => Customer(
        id: id,
        name: name,
        currency: currency,
        creditLimitMinor: newLimitMinor,
        phone: phone,
        createdAt: createdAt,
        deletion: deletion,
      );

  Customer withDeletion(SoftDeleteState newState) => Customer(
        id: id,
        name: name,
        currency: currency,
        creditLimitMinor: creditLimitMinor,
        phone: phone,
        createdAt: createdAt,
        deletion: newState,
      );
}
