/// عكس المستندات (Reversal) بدل التعديل — القاعدة 8 من الميثاق.
///
/// كل مستند مرحَّل (بقيد يومية) لا يُعدل ولا يُحذف إطلاقاً؛ الخطأ يُصحَّح
/// بمستند عكسي مرتبط بالأصل (reversalOf) يقيد قيوده المدين/دائن معكوسة
/// ويعيد المخزون والصندوق والذمم بالعكس، ويُعلِّم الأصل «معكوساً» عبر
/// سجل [ReversalDocState] — بلا حذف ولا تعديل على صفوف الأصل.
///
/// القواعد المحكمة هنا:
/// • العكس للمدير حصراً (صلاحية voidInvoice الموثقة — نمط إلغاء الفاتورة).
/// • السبب إلزامي — عكس بلا سبب مرفوض.
/// • لا عكس لمستند سبق أن عُكس (العكس مرة واحدة حصراً).
/// • لا تعديل لمستند بعكس أو ترحيل — أي محاولة تعديل ترمي
///   [PostedDocumentEditException] وهي [PermissionDeniedException] برسالة
///   عربية صريحة: «استخدم عكس المستند بدلاً من التعديل».
/// • كل حسابات المال int بالوحدة الصغرى حصراً (القاعدة 1).
library;

import 'package:governance/governance.dart';

import 'cash_register.dart';
import 'direct_purchase.dart';
import 'fixed_assets.dart';
import 'in_memory_db.dart';
import 'inventory_service.dart';
import 'purchases.dart';
import 'sale_return.dart';
import 'sales_cash.dart';

/// استثناء محاولة تعديل مستند مرحَّل أو معكوس — نسخة من
/// [PermissionDeniedException] برسالة عربية توجيهية صريحة.
class PostedDocumentEditException extends PermissionDeniedException {
  /// معرّف المستند الذي حُاول تعديله.
  final String docId;

  /// هل المستند معكوس أم مرحَّل فقط؟ — لصياغة الرسالة.
  final bool wasReversed;

  PostedDocumentEditException({
    required UserSession session,
    required this.docId,
    required this.wasReversed,
  }) : super(session.userId, session.role, Permission.voidInvoice);

  @override
  String toString() =>
      'لا يُعدل المستند المرحّل ($docId) — '
      '${wasReversed ? "وهو معكوس أصلاً — " : ""}'
      'استخدم عكس المستند بدلاً من التعديل';
}

/// مستند عكسي واحد — يرتبط بالمستند الأصلي (reversalOf) ولا يُعدل بعد
/// الإنشاء. المبلغ موجب حصراً (إشارة العكس تحملها القيود المعكوسة نفسها).
class ReversalDocState {
  /// معرّف المستند العكسي — RV-n.
  final String id;

  /// معرّف المستند الأصلي الذي عُكس (reversalOf).
  final String reversalOfId;

  /// نوع المستند الأصلي — sales-invoice | supplier-invoice | direct-purchase |
  /// sale-return | cash-voucher | journal-entry.
  final String originalDocType;

  /// إجمالي القيمة المعكوسة (موجب حصراً) بعملة الأصل.
  final int amountMinor;
  final String currencyCode;

  /// سبب العكس — إلزامي حصراً.
  final String reason;

  /// الفاعل الحقيقي (userId) الذي نفّذ العكس.
  final String createdBy;
  final DateTime createdAt;

  ReversalDocState({
    required this.id,
    required this.reversalOfId,
    required this.originalDocType,
    required int amountMinor,
    required this.currencyCode,
    required this.reason,
    required this.createdBy,
    required this.createdAt,
  }) : amountMinor = amountMinor {
    if (amountMinor < 0) {
      throw ArgumentError('قيمة العكس موجبة حصراً — الإشارة تحملها '
          'القيود المعكوسة');
    }
  }
}

/// خدمة العكس — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية) ففشل أي
/// خطوة يتراجع بكل شيء: لا مستند عكسي جزئي ولا قيد ناقص ولا سطر تدقيق
/// لعملية فشلت (سلوك Block D الموثق).
class ReversalService {
  final InMemoryDb db;
  final InventoryService inventory;
  final CashRegisterService cash;

  ReversalService(this.db, this.inventory, this.cash);

  // ═══════════════════════════════════════════════════════════════════
  // قراءات الحالة — تستعملها الواجهة والتتبع
  // ═══════════════════════════════════════════════════════════════════

  /// هل عُكس هذا المستند سابقاً؟ — بنظرة على سجل العكسات إلحاقي حصراً.
  bool isReversed(String docId) =>
      db.reversalDocs.values.any((r) => r.reversalOfId == docId);

  /// المستند العكسي المرتبط بمستند معين — null إن لم يُعكس.
  ReversalDocState? reversalOf(String docId) {
    for (final r in db.reversalDocs.values) {
      if (r.reversalOfId == docId) return r;
    }
    return null;
  }

  /// هل المستند مرحَّل؟ — وجود قيد يومية صاحبه (docId) يعني ترحيل فعلي.
  bool isPosted(String docId) =>
      db.journalEntries.any((e) => e.docId == docId);

  /// بوابة منع التعديل بعد الترحيل — المستند المرحَّل أو المعكوس لا يُعدل:
  /// أي محاولة تعديل/حذف ترمي [PostedDocumentEditException] (وهي
  /// PermissionDeniedException) برسالة عربية «استخدم عكس المستند بدلاً
  /// من التعديل».
  void assertEditable({
    required UserSession session,
    required String docId,
  }) {
    final reversed = isReversed(docId);
    if (reversed || isPosted(docId)) {
      throw PostedDocumentEditException(
        session: session,
        docId: docId,
        wasReversed: reversed,
      );
    }
  }

  /// بوابة منع العكس المزدوج — المستند المعكوس لا يُعكس ثانية.
  void assertNotReversed(String docId) {
    if (isReversed(docId)) {
      final rv = reversalOf(docId)!;
      throw StateError(
          'المستند ($docId) سبق أن عُكس بمستند عكسي ${rv.id} — '
          'العكس مرة واحدة حصراً');
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // بوابة العكس الموحدة
  // ═══════════════════════════════════════════════════════════════════

  /// عكس فاتورة بيع — المدير حصراً بسبب إلزامي:
  /// مستند عكسي + قيود معكوسة متوازنة + مخزون رجع بلقطة التكلفة +
  /// صندوق رجع (للتحصيل النقدي) أو ذمة عميل مرجعة (للآجل) + تعليم الأصل
  /// معكوساً + سطر تدقيق document-reversed بالسبب.
  ReversalDocState reverseSalesInvoice({
    required UserSession session,
    required String invoiceId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.voidInvoice);
    _requireReason(reason);
    assertNotReversed(invoiceId);
    final invoice = db.salesInvoices[invoiceId];
    if (invoice == null) {
      throw StateError('فاتورة بيع غير موجودة ($invoiceId)');
    }
    if (invoice.status == SalesInvoiceStatus.voided) {
      throw StateError('فاتورة ملغاة ($invoiceId) — لا عكس على الملغاة');
    }

    final rvId = 'RV-${db.nextSequence('reversal-doc')}';

    // 1) القيود المعكوسة — مدين/دائن معكوسة لكل قيد صاحب الفاتورة.
    final swapped = _swapEntriesForDoc(
      docId: invoiceId,
      rvId: rvId,
      at: at,
      actor: session.userId,
    );
    if (swapped.isEmpty) {
      throw StateError('فاتورة بلا قيود مرحّلة ($invoiceId) — لا عكس');
    }

    // 2) المخزون رجع — بلقطة تكلفة سطر الفاتورة (لا يعيد تسعير WAC).
    for (final line in invoice.lines) {
      inventory.receiveFromSaleReturn(
        itemId: line.itemId,
        qty: line.qty,
        unitCostMinor: line.costSnapshotMinor,
        branchId: invoice.branchId,
        warehouseId: invoice.warehouseId,
        actor: session.userId,
        at: at,
        docRef: rvId,
      );
    }

    // 3) الصندوق رجع — كل تحصيل نقدي مرتبط بالفاتورة يُسحب من صندوقه
    // بعملة الصندوق نفسها (دفعة سابقة بحقل invoiceRef). لقطة الدفعات
    // أولاً — recordPayment يضيف صفوفاً جديدة فالمرور المباشر مرفوض.
    final incomingPayments = List.of(
      db.payments.where((p) =>
          p.invoiceRef == invoiceId &&
          p.direction == PaymentDirection.incoming),
    );
    for (final p in incomingPayments) {
      final register = db.cashRegisters[p.registerId];
      if (register == null || register.balanceMinor < p.amountMinor) {
        throw StateError('رصيد الصندوق ${p.registerId} لا يكفي استرداد '
            'التحصيل ${p.amountMinor} — العكس مرفوض');
      }
      db.cashRegisters[p.registerId] =
          register.withBalance(register.balanceMinor - p.amountMinor);
      cash.recordPayment(
        session: session,
        direction: PaymentDirection.outgoing,
        registerId: p.registerId,
        amountMinor: p.amountMinor,
        currencyCode: p.currencyCode,
        memo: 'استرداد تحصيل فاتورة $invoiceId (عكس $rvId)',
        at: at,
        invoiceRef: invoiceId,
        exchangeRateMicro: p.exchangeRateMicro,
      );
    }

    // 4) المستند العكسي المرتبط بالأصل.
    final rv = ReversalDocState(
      id: rvId,
      reversalOfId: invoiceId,
      originalDocType: 'sales-invoice',
      amountMinor: invoice.totalMinor,
      currencyCode: invoice.currencyCode,
      reason: reason.trim(),
      createdBy: session.userId,
      createdAt: at,
    );
    db.reversalDocs[rvId] = rv;

    // 5) سطر التدقيق — document-reversed مع السبب.
    db.audit.append(
      actor: session.userId,
      action: 'document-reversed',
      docType: 'reversal',
      docRef: rvId,
      payload: {
        'reversalOf': invoiceId,
        'originalDocType': 'sales-invoice',
        'reason': reason.trim(),
        'amountMinor': invoice.totalMinor,
        'currencyCode': invoice.currencyCode,
        'swappedEntries': swapped.length,
      },
      at: at,
    );
    return rv;
  }

  /// عكس فاتورة شراء (فاتورة مورد) — المدير حصراً بسبب إلزامي:
  /// قيود GRNI/الذمة معكوسة + الصندوق رجع للسدادات النقدية + الأصل معلَّم.
  ReversalDocState reverseSupplierInvoice({
    required UserSession session,
    required String invoiceId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.voidInvoice);
    _requireReason(reason);
    assertNotReversed(invoiceId);
    final invoice = db.supplierInvoices[invoiceId];
    if (invoice == null) {
      throw StateError('فاتورة مورد غير موجودة ($invoiceId)');
    }

    final rvId = 'RV-${db.nextSequence('reversal-doc')}';
    final swapped = _swapEntriesForDoc(
      docId: invoiceId,
      rvId: rvId,
      at: at,
      actor: session.userId,
    );
    if (swapped.isEmpty) {
      throw StateError('فاتورة مورد بلا قيود مرحّلة ($invoiceId) — لا عكس');
    }
    _restoreCashForPayments(
      session: session,
      invoiceId: invoiceId,
      rvId: rvId,
      at: at,
    );
    final rv = ReversalDocState(
      id: rvId,
      reversalOfId: invoiceId,
      originalDocType: 'supplier-invoice',
      amountMinor: invoice.totalMinor,
      currencyCode: invoice.currencyCode,
      reason: reason.trim(),
      createdBy: session.userId,
      createdAt: at,
    );
    db.reversalDocs[rvId] = rv;
    db.audit.append(
      actor: session.userId,
      action: 'document-reversed',
      docType: 'reversal',
      docRef: rvId,
      payload: {
        'reversalOf': invoiceId,
        'originalDocType': 'supplier-invoice',
        'reason': reason.trim(),
        'amountMinor': invoice.totalMinor,
        'currencyCode': invoice.currencyCode,
        'swappedEntries': swapped.length,
      },
      at: at,
    );
    return rv;
  }

  /// عكس فاتورة الشراء المباشر — المدير حصراً بسبب إلزامي:
  /// القيود معكوسة + الصندوق رجع للسداد النقدي + البضاعة تخرج من المخزون
  /// (العكس الكامل للعملة الواحدة).
  ReversalDocState reverseDirectPurchase({
    required UserSession session,
    required String invoiceId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.voidInvoice);
    _requireReason(reason);
    assertNotReversed(invoiceId);
    final invoice = db.directPurchaseInvoices[invoiceId];
    if (invoice == null) {
      throw StateError('فاتورة شراء مباشر غير موجودة ($invoiceId)');
    }

    final rvId = 'RV-${db.nextSequence('reversal-doc')}';
    final swapped = _swapEntriesForDoc(
      docId: invoiceId,
      rvId: rvId,
      at: at,
      actor: session.userId,
    );
    if (swapped.isEmpty) {
      throw StateError('فاتورة شراء مباشر بلا قيود مرحّلة ($invoiceId) — لا عكس');
    }
    // البضاعة تخرج — عكس الاستلام (يرفض الناقص قبل أي كتابة).
    for (final line in invoice.lines) {
      inventory.issueForSale(
        itemId: line.itemId,
        qty: line.qty,
        branchId: invoice.branchId,
        warehouseId: invoice.warehouseId,
        actor: session.userId,
        at: at,
        docRef: rvId,
      );
    }
    _restoreCashForPayments(
      session: session,
      invoiceId: invoiceId,
      rvId: rvId,
      at: at,
    );
    final rv = ReversalDocState(
      id: rvId,
      reversalOfId: invoiceId,
      originalDocType: 'direct-purchase',
      amountMinor: invoice.totalMinor,
      currencyCode: invoice.currencyCode,
      reason: reason.trim(),
      createdBy: session.userId,
      createdAt: at,
    );
    db.reversalDocs[rvId] = rv;
    db.audit.append(
      actor: session.userId,
      action: 'document-reversed',
      docType: 'reversal',
      docRef: rvId,
      payload: {
        'reversalOf': invoiceId,
        'originalDocType': 'direct-purchase',
        'reason': reason.trim(),
        'amountMinor': invoice.totalMinor,
        'currencyCode': invoice.currencyCode,
        'swappedEntries': swapped.length,
      },
      at: at,
    );
    return rv;
  }

  /// عكس مرتجع بيع — المدير حصراً بسبب إلزامي: القيود معكوسة والكميات
  /// تخرج من المخزون من جديد.
  ReversalDocState reverseSaleReturn({
    required UserSession session,
    required String returnId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.voidInvoice);
    _requireReason(reason);
    assertNotReversed(returnId);
    final ret = db.saleReturns.where((r) => r.id == returnId).firstOrNull;
    if (ret == null) {
      throw StateError('مرتجع بيع غير موجود ($returnId)');
    }
    final invoice = db.salesInvoices[ret.invoiceId];
    final rvId = 'RV-${db.nextSequence('reversal-doc')}';
    final swapped = _swapEntriesForDoc(
      docId: returnId,
      rvId: rvId,
      at: at,
      actor: session.userId,
    );
    if (swapped.isEmpty) {
      throw StateError('مرتجع بلا قيود مرحّلة ($returnId) — لا عكس');
    }
    // عكس عودة المخزون: الكميات المرتجعة تخرج من جديد (يرفض الناقص).
    for (final line in ret.lines) {
      inventory.issueForSale(
        itemId: invoice!.lines[line.lineIndex].itemId,
        qty: line.qty,
        branchId: ret.branchId,
        warehouseId: ret.warehouseId,
        actor: session.userId,
        at: at,
        docRef: rvId,
      );
    }
    final rv = ReversalDocState(
      id: rvId,
      reversalOfId: returnId,
      originalDocType: 'sale-return',
      amountMinor: ret.totalRevenueMinor,
      currencyCode: ret.currency,
      reason: reason.trim(),
      createdBy: session.userId,
      createdAt: at,
    );
    db.reversalDocs[rvId] = rv;
    db.audit.append(
      actor: session.userId,
      action: 'document-reversed',
      docType: 'reversal',
      docRef: rvId,
      payload: {
        'reversalOf': returnId,
        'originalDocType': 'sale-return',
        'reason': reason.trim(),
        'amountMinor': rv.amountMinor,
        'currencyCode': rv.currencyCode,
        'swappedEntries': swapped.length,
      },
      at: at,
    );
    return rv;
  }

  /// عكس سند صندوق (سند مصروفات) — المدير حصراً بسبب إلزامي:
  /// القيد معكوس والقيمة تعود للصندوق بعملته.
  ReversalDocState reverseCashVoucher({
    required UserSession session,
    required String voucherId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.voidInvoice);
    _requireReason(reason);
    assertNotReversed(voucherId);
    final voucher =
        db.expenseVouchers.where((v) => v.id == voucherId).firstOrNull;
    if (voucher == null) {
      throw StateError('سند صندوق غير موجود ($voucherId)');
    }
    final rvId = 'RV-${db.nextSequence('reversal-doc')}';
    final swapped = _swapEntriesForDoc(
      docId: voucherId,
      rvId: rvId,
      at: at,
      actor: session.userId,
    );
    if (swapped.isEmpty) {
      throw StateError('سند بلا قيد مرحّل ($voucherId) — لا عكس');
    }
    // القيمة تعود للصندوق.
    final register = db.cashRegisters[voucher.registerId];
    if (register == null) {
      throw StateError('صندوق السند غير موجود (${voucher.registerId})');
    }
    db.cashRegisters[voucher.registerId] = register
        .withBalance(register.balanceMinor + voucher.amountMinor);
    cash.recordPayment(
      session: session,
      direction: PaymentDirection.incoming,
      registerId: voucher.registerId,
      amountMinor: voucher.amountMinor,
      currencyCode: register.currencyCode,
      memo: 'استرداد سند مصروف $voucherId (عكس $rvId)',
      at: at,
      invoiceRef: voucherId,
    );
    final rv = ReversalDocState(
      id: rvId,
      reversalOfId: voucherId,
      originalDocType: 'cash-voucher',
      amountMinor: voucher.amountMinor,
      currencyCode: voucher.currency,
      reason: reason.trim(),
      createdBy: session.userId,
      createdAt: at,
    );
    db.reversalDocs[rvId] = rv;
    db.audit.append(
      actor: session.userId,
      action: 'document-reversed',
      docType: 'reversal',
      docRef: rvId,
      payload: {
        'reversalOf': voucherId,
        'originalDocType': 'cash-voucher',
        'reason': reason.trim(),
        'amountMinor': voucher.amountMinor,
        'currencyCode': voucher.currency,
        'swappedEntries': swapped.length,
      },
      at: at,
    );
    return rv;
  }

  /// عكس قيد يدوي — المدير حصراً بسبب إلزامي: قيد جديد متوازن بأسطر
  /// معكوسة مرتبط بالقيد الأصلي (docId العكسي RV-n والمذكرة تحمل معرّفه).
  ReversalDocState reverseJournalEntry({
    required UserSession session,
    required String entryId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.voidInvoice);
    _requireReason(reason);
    assertNotReversed(entryId);
    final entry = db.journalEntries
        .where((e) => e.id == entryId)
        .firstOrNull;
    if (entry == null) {
      throw StateError('قيد غير موجود ($entryId)');
    }
    final rvId = 'RV-${db.nextSequence('reversal-doc')}';
    _swapSingleEntry(entry: entry, rvId: rvId, at: at, actor: session.userId);
    final amount = entry.totalDebitMinor;
    final rv = ReversalDocState(
      id: rvId,
      reversalOfId: entryId,
      originalDocType: 'journal-entry',
      amountMinor: amount,
      currencyCode: db.baseCurrencyCode,
      reason: reason.trim(),
      createdBy: session.userId,
      createdAt: at,
    );
    db.reversalDocs[rvId] = rv;
    db.audit.append(
      actor: session.userId,
      action: 'document-reversed',
      docType: 'reversal',
      docRef: rvId,
      payload: {
        'reversalOf': entryId,
        'originalDocType': 'journal-entry',
        'reason': reason.trim(),
        'amountMinor': amount,
        'currencyCode': db.baseCurrencyCode,
        'swappedEntries': 1,
      },
      at: at,
    );
    return rv;
  }

  // ═══════════════════════════════════════════════════════════════════
  // الأدوات الداخلية
  // ═══════════════════════════════════════════════════════════════════

  void _requireReason(String reason) {
    if (reason.trim().isEmpty) {
      throw ArgumentError('سبب العكس إلزامي — العكس بلا سبب مرفوض');
    }
  }

  /// قلب أسطر كل قيود المستند: كل سطر مدين يصير دائناً والعكس، قيداً
  /// متوازناً بالبناء (JournalEntry.balanced يرفض أي خلل قبل الكتابة).
  List<JournalEntry> _swapEntriesForDoc({
    required String docId,
    required String rvId,
    required DateTime at,
    required String actor,
  }) {
    final originals = db.journalEntries
        .where((e) => e.docId == docId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    for (final original in originals) {
      _swapSingleEntry(
          entry: original, rvId: rvId, at: at, actor: actor);
    }
    return originals;
  }

  void _swapSingleEntry({
    required JournalEntry entry,
    required String rvId,
    required DateTime at,
    required String actor,
  }) {
    final swappedLines = <JournalLine>[
      for (final line in entry.lines)
        JournalLine(
          account: line.account,
          debitMinor: line.creditMinor,
          creditMinor: line.debitMinor,
          branchId: line.branchId,
          warehouseId: line.warehouseId,
          memo: 'عكس قيد ${entry.id} — ${line.memo}',
        ),
    ];
    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'document-reversal',
      docId: rvId,
      lines: swappedLines,
    ));
  }

  /// استرداد سدادات نقدية صادرة على فاتورة — تعود القيمة لصندوقها بعملته.
  void _restoreCashForPayments({
    required UserSession session,
    required String invoiceId,
    required String rvId,
    required DateTime at,
  }) {
    // لقطة السدادات الصادرة أولاً — recordPayment يضيف صفوفاً جديدة
    // فالمرور المباشر على الجدول الإلحاقي مرفوض.
    final outgoingPayments = List.of(
      db.payments.where((p) =>
          p.invoiceRef == invoiceId &&
          p.direction == PaymentDirection.outgoing),
    );
    for (final p in outgoingPayments) {
      final register = db.cashRegisters[p.registerId];
      if (register == null) {
        throw StateError('صندوق السداد غير موجود (${p.registerId})');
      }
      db.cashRegisters[p.registerId] =
          register.withBalance(register.balanceMinor + p.amountMinor);
      cash.recordPayment(
        session: session,
        direction: PaymentDirection.incoming,
        registerId: p.registerId,
        amountMinor: p.amountMinor,
        currencyCode: p.currencyCode,
        memo: 'استرداد سداد فاتورة $invoiceId (عكس $rvId)',
        at: at,
        invoiceRef: invoiceId,
        exchangeRateMicro: p.exchangeRateMicro,
      );
    }
  }
}
