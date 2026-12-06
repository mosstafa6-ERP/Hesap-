/// نموذج الفاتورة الموسَّع — المخرجات 2، 3، 4، 7، 9 من بطاقة T8.
///
/// البناء نفسه هو بوابة الرفض: المال بالوحدة الصغرى عبر IntAudit، الضريبة
/// على مستوى السطر ومجموع ضريبة السطور = ضريبة الإجمالي **بالضبط** (تعريف
/// بنيوي بلا فجوة)، توزيع خصم الفاتورة بلا فجوة (الباقي الأكبر)، والآجل
/// يتطلب عميلاً مسجلاً. لقطة التكلفة من T5 تُمرَّر من الخدمة لحظة البيع (د4).
library;

import 'package:governance/governance.dart';

import '../o2c_exceptions.dart';

/// طرق الدفع الموثقة — البطاقات تُسوى مع T9 (تأجيل د22).
enum PaymentMethod { cash, card }

/// خط دفع واحد — المبلغ موجب حصراً (الصفر والسالب يرفضهما البناء).
/// المعامل Object? مع بوابة بناء زمنية (نمط د1 الموثق لـ PosPaymentLine):
/// تمرير double ديناميكياً يرمي [DoubleMoneyForbiddenException] أثناء البناء.
class PaymentLine {
  final PaymentMethod method;
  final int amountMinor;

  PaymentLine({required this.method, required Object? amountMinor})
      : amountMinor = IntAudit.requirePositive(amountMinor, name: 'amountMinor');
}

/// مواصفات سطر خام — التكلفة لقطة من الخدمة لحظة البيع (د4).
class InvoiceLineSpec {
  final String itemId;
  final String itemName;
  final int qty;
  final int unitPriceMinor;
  final int costMinor;
  final int vatBasisPoints;
  final int lineDiscountMinor;

  const InvoiceLineSpec({
    required this.itemId,
    required this.itemName,
    required this.qty,
    required this.unitPriceMinor,
    required this.costMinor,
    required this.vatBasisPoints,
    this.lineDiscountMinor = 0,
  });
}

/// سطر فاتورة مكتمل الحساب — تُبنى حصراً عبر [Invoice.build].
class InvoiceLine {
  final String itemId;
  final String itemName;
  final int qty;
  final int unitPriceMinor;
  final int costMinor;
  final int vatBasisPoints;
  final int lineDiscountMinor;
  final int invoiceDiscountShareMinor;
  final int grossMinor;
  final int netMinor;
  final int vatMinor;

  const InvoiceLine._({
    required this.itemId,
    required this.itemName,
    required this.qty,
    required this.unitPriceMinor,
    required this.costMinor,
    required this.vatBasisPoints,
    required this.lineDiscountMinor,
    required this.invoiceDiscountShareMinor,
    required this.grossMinor,
    required this.netMinor,
    required this.vatMinor,
  });

  /// تكلفة هذا السطر من إجمالي تكلفة الفاتورة (للقيد).
  int get costTotalMinor => qty * costMinor;
}

/// فاتورة بيع — الهوية هي الرقم القانوني نفسه (`INV-000001`...).
class Invoice {
  final String id;
  final DateTime at;
  final int branchId;
  final int warehouseId;
  final String currency;
  final String? customerId;
  final String? shiftId;
  final List<InvoiceLine> lines;
  final List<PaymentLine> payments;
  final int invoiceDiscountMinor;
  final int totalGrossMinor;
  final int totalDiscountMinor;
  final int totalNetMinor;
  final int totalVatMinor;
  final int totalMinor;
  final int paidMinor;
  final int creditMinor;
  final SoftDeleteState deletion;
  final String? voidReason;

  Invoice._({
    required this.id,
    required this.at,
    required this.branchId,
    required this.warehouseId,
    required this.currency,
    required this.customerId,
    required this.shiftId,
    required List<InvoiceLine> lines,
    required List<PaymentLine> payments,
    required this.invoiceDiscountMinor,
    required this.totalGrossMinor,
    required this.totalDiscountMinor,
    required this.totalNetMinor,
    required this.totalVatMinor,
    required this.totalMinor,
    required this.paidMinor,
    required this.creditMinor,
    this.deletion = const SoftDeleteState(),
    this.voidReason,
  })  : lines = List.unmodifiable(lines),
        payments = List.unmodifiable(payments);

  bool get isDeleted => deletion.isDeleted;
  bool get isDeferred => creditMinor > 0;

  /// نسخة ملغاة منطقياً — الرقم القانوني يبقى محفوظاً (المخرج 7).
  Invoice withVoid(SoftDeleteState newState, String reason) => Invoice._(
        id: id,
        at: at,
        branchId: branchId,
        warehouseId: warehouseId,
        currency: currency,
        customerId: customerId,
        shiftId: shiftId,
        lines: lines,
        payments: payments,
        invoiceDiscountMinor: invoiceDiscountMinor,
        totalGrossMinor: totalGrossMinor,
        totalDiscountMinor: totalDiscountMinor,
        totalNetMinor: totalNetMinor,
        totalVatMinor: totalVatMinor,
        totalMinor: totalMinor,
        paidMinor: paidMinor,
        creditMinor: creditMinor,
        deletion: newState,
        voidReason: reason,
      );

  /// البوابة الوحيدة لبناء فاتورة — كل بوابات المال والضريبة والخصم هنا.
  factory Invoice.build({
    required String id,
    required DateTime at,
    required int branchId,
    required int warehouseId,
    required String currency,
    String? customerId,
    String? shiftId,
    required List<InvoiceLineSpec> specs,
    List<PaymentLine> payments = const [],
    Object? invoiceDiscountMinor = 0,
  }) {
    if (id.trim().isEmpty) throw ArgumentError('الرقم القانوني إلزامي');
    if (currency.trim().isEmpty) throw ArgumentError('عملة الفاتورة إلزامية');
    if (specs.isEmpty) throw StateError('فاتورة بلا سطور مرفوضة');
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية على الفاتورة (القاعدة 3)');
    }
    final discountMinor =
        IntAudit.requireIntMoney(invoiceDiscountMinor, name: 'invoiceDiscountMinor');

    // 1) بوابات كل سطر + الإجماليات الخام.
    final grosses = <int>[];
    final netsBeforeInvoiceDiscount = <int>[];
    for (var i = 0; i < specs.length; i++) {
      final s = specs[i];
      IntAudit.requirePositive(s.qty, name: 'specs[$i].qty');
      IntAudit.requireIntMoney(s.unitPriceMinor, name: 'specs[$i].unitPriceMinor');
      IntAudit.requireIntMoney(s.costMinor, name: 'specs[$i].costMinor');
      IntAudit.requireIntMoney(s.lineDiscountMinor, name: 'specs[$i].lineDiscountMinor');
      if (s.itemId.trim().isEmpty || s.itemName.trim().isEmpty) {
        throw ArgumentError('معرّف الصنف واسمه إلزاميان على كل سطر');
      }
      if (s.vatBasisPoints < 0 || s.vatBasisPoints > 10000) {
        throw RangeError('نقاط أساس الضريبة بين 0 و10000 (السطر $i: ${s.vatBasisPoints})');
      }
      final gross = s.qty * s.unitPriceMinor;
      if (s.lineDiscountMinor > gross) {
        throw LineDiscountExceededException(i, gross, s.lineDiscountMinor);
      }
      grosses.add(gross);
      netsBeforeInvoiceDiscount.add(gross - s.lineDiscountMinor);
    }

    // 2) بوابة خصم الفاتورة + التوزيع بلا فجوة (الباقي الأكبر — قرار وثيقة T8).
    final netBeforeTotal = netsBeforeInvoiceDiscount.fold(0, (a, b) => a + b);
    if (discountMinor > netBeforeTotal) {
      throw InvoiceDiscountExceededException(netBeforeTotal, discountMinor);
    }
    final shares = _allocateProportionally(
      total: discountMinor,
      weights: netsBeforeInvoiceDiscount,
    );

    // 3) الضريبة: على مستوى السطر، وإجمالي الفاتورة = مجموع السطور بالضبط.
    final lines = <InvoiceLine>[];
    var totalNet = 0;
    var totalVat = 0;
    var totalGross = 0;
    var totalLineDiscount = 0;
    for (var i = 0; i < specs.length; i++) {
      final s = specs[i];
      final net = netsBeforeInvoiceDiscount[i] - shares[i];
      final vat = IntAudit.applyRate(net, IntAudit.rateFromBasisPoints(s.vatBasisPoints));
      lines.add(InvoiceLine._(
        itemId: s.itemId,
        itemName: s.itemName,
        qty: s.qty,
        unitPriceMinor: s.unitPriceMinor,
        costMinor: s.costMinor,
        vatBasisPoints: s.vatBasisPoints,
        lineDiscountMinor: s.lineDiscountMinor,
        invoiceDiscountShareMinor: shares[i],
        grossMinor: grosses[i],
        netMinor: net,
        vatMinor: vat,
      ));
      totalGross += grosses[i];
      totalNet += net;
      totalVat += vat;
      totalLineDiscount += s.lineDiscountMinor;
    }
    final total = totalNet + totalVat;

    // 4) الدفعات والآجل: المجموع = الإجمالي بالضبط، والآجل يتطلب عميلاً (البند 9).
    var paid = 0;
    for (final p in payments) {
      paid += p.amountMinor;
    }
    if (paid > total) {
      throw StateError('مجموع الدفعات $paid يتجاوز إجمالي الفاتورة $total — الزائد مرفوض');
    }
    final credit = total - paid;
    if (credit > 0 && customerId == null) {
      throw DeferredSaleWithoutCustomerException(credit);
    }

    return Invoice._(
      id: id,
      at: at,
      branchId: branchId,
      warehouseId: warehouseId,
      currency: currency,
      customerId: customerId,
      shiftId: shiftId,
      lines: lines,
      payments: payments,
      invoiceDiscountMinor: discountMinor,
      totalGrossMinor: totalGross,
      totalDiscountMinor: totalLineDiscount + discountMinor,
      totalNetMinor: totalNet,
      totalVatMinor: totalVat,
      totalMinor: total,
      paidMinor: paid,
      creditMinor: credit,
    );
  }

  /// توزيع تناسبي بطريقة الباقي الأكبر — مجموع النتائج = [total] بالضبط.
  static List<int> _allocateProportionally({
    required int total,
    required List<int> weights,
  }) {
    if (weights.isEmpty) throw ArgumentError('أوزان التوزيع غير فارغة');
    final weightSum = weights.fold(0, (a, b) => a + b);
    if (weightSum <= 0) throw ArgumentError('أوزان التوزيع موجبة');
    if (total < 0) throw ArgumentError('قيمة التوزيع غير سالبة');
    final result = weights.map((w) => (total * w) ~/ weightSum).toList();
    var remainder = total - result.fold(0, (a, b) => a + b);
    final order = List<int>.generate(weights.length, (i) => i);
    order.sort((a, b) {
      final fa = (total * weights[a]) % weightSum;
      final fb = (total * weights[b]) % weightSum;
      if (fa != fb) return fb - fa; // الباقي الأكبر أولاً
      return a - b; // الثبات: الترتيب الأصلي عند التعادل
    });
    var k = 0;
    while (remainder > 0 && k < order.length) {
      result[order[k]] += 1;
      remainder--;
      k++;
    }
    return result;
  }
}
