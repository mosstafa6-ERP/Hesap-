/// التتبع الكامل للمستندات — من الإنشاء حتى العكس/الإغلاق (واجهة 7.1.0).
///
/// خدمة قراءة حصراً: تبني أحداث التايملاين الموحدة لكل مستند من
/// (سجل التدقيق + القيود + الدفعات + حركات المخزون + المستندات المرتبطة
/// + سجل العكسات)، وتبني مراحل دورة P2P المرئية، وتحسب المطابقة الثلاثية
/// للتنبيه، وتاريخ إجراءات الموظف. لا كتابة إطلاقاً — كل قراءة مشتقة من
/// المصدر الواحد للحقيقة في [InMemoryDb]، والمال int بالوحدة الصغرى حصراً.
library;

import 'package:governance/governance.dart';

import 'in_memory_db.dart';
import 'purchases.dart';
import 'three_way_match.dart';

/// نوع الحدث للتصنيف اللوني في الواجهة.
enum TrackingEventKind {
  create,
  entry,
  cash,
  inventory,
  status,
  payment,
  reversal,
  hr,
  other,
}

/// حدث واحد في تايملاين المستند أو الموظف — (الوقت، الفاعل، الحدث،
/// الحالة، ملاحظة) كما يتطلب عقد التتبع الموحد.
class TrackingEvent {
  final DateTime at;

  /// الفاعل الحقيقي — userId من سجل التدقيق أو المستند نفسه.
  final String actor;

  /// مفتاح الحدث الخام (sale-cash، goods-received، document-reversed…).
  final String actionKey;

  /// العنوان العربي المعروض.
  final String titleAr;

  /// تفصيل اختياري عربي (المبلغ، الصندوق، السبب…).
  final String detailAr;

  /// الحالة الظاهرة على الحدث (اختيارية) — مثال: متوازن/معكوس.
  final String? statusAr;
  final TrackingEventKind kind;

  /// مرجع الكيان المرتبط (JE-1، PAY-2، RV-1، GRN-1…) للنقر والتنقل.
  final String? refId;

  /// ترتيب حاسم عند تساوي الزمن — رقم لاحقة المعرّف أو seq التدقيق.
  final int orderHint;

  const TrackingEvent({
    required this.at,
    required this.actor,
    required this.actionKey,
    required this.titleAr,
    this.detailAr = '',
    this.statusAr,
    required this.kind,
    this.refId,
    required this.orderHint,
  });
}

/// مرجع مستند مرتبط — للأب (المصدر) أو الابن (المشتق).
class RelatedDocRef {
  /// اتجاه الارتباط — أب أو ابن.
  final bool isParent;
  final String docId;

  /// التسمية العربية لنوع المستند.
  final String docTypeAr;

  /// الحالة الظاهرة (اختيارية).
  final String statusAr;

  const RelatedDocRef({
    required this.isParent,
    required this.docId,
    required this.docTypeAr,
    this.statusAr = '',
  });
}

/// مرحلة واحدة من دورة P2P المرئية.
class P2pStage {
  final String titleAr;
  final bool done;

  /// من قام بها — userId الحقيقي، أو '-' قبل الإتمام.
  final String actor;

  /// وقت الإتمام، أو null قبل الإتمام.
  final DateTime? at;
  const P2pStage({
    required this.titleAr,
    required this.done,
    this.actor = '-',
    this.at,
  });
}

/// خدمة التتبع — قراءات مشتقة حصراً.
class DocumentTrackingService {
  final InMemoryDb db;

  DocumentTrackingService(this.db);

  // ═══════════════════════════════════════════════════════════════════
  // تايملاين المستند الموحد
  // ═══════════════════════════════════════════════════════════════════

  /// كل قيود اليومية صاحبة المستند (docId) بترتيب إنشائها.
  List<JournalEntry> entriesForDoc(String docId) => db.journalEntries
      .where((e) => e.docId == docId)
      .toList()
    ..sort((a, b) => a.id.compareTo(b.id));

  /// كل صفوف التدقيق المطابقة للمستند (docRef = رقم المستند).
  List<AuditRow> auditRowsForDoc(String docId) =>
      db.audit.rows.where((r) => r.docRef == docId).toList();

  /// تايملاين موحد لكل مستند — الأحداث بترتيب زمني تصاعدي حاسم حتى مع
  /// تساوي الطوابع الزمنية (orderHint من seq التدقيق أو لاحقة المعرّف).
  List<TrackingEvent> eventsForDocument(String docId) {
    final events = <TrackingEvent>[];

    // 1) صفوف التدقيق — المصدر الأول للوقائع (docRef = رقم المستند).
    for (final row in db.audit.rows.where((r) => r.docRef == docId)) {
      events.add(TrackingEvent(
        at: row.at,
        actor: row.actor,
        actionKey: row.action,
        titleAr: actionTitleAr(row.action),
        detailAr: _auditDetailAr(row.payload, row.action),
        kind: _kindOfAction(row.action),
        refId: docId,
        orderHint: row.seq,
      ));
    }

    // 2) القيود المرحّلة صاحبة المستند — قيد الإنشاء وقيد السداد وقيد العكس.
    for (final e in entriesForDoc(docId)) {
      events.add(TrackingEvent(
        at: e.at,
        actor: '-',
        actionKey: 'journal-entry',
        titleAr: 'قيد يومية مرحّل (${e.docType})',
        detailAr: '${e.id} — مدين ${e.totalDebitMinor} • دائن '
            '${e.totalCreditMinor}',
        statusAr:
            e.totalDebitMinor == e.totalCreditMinor ? 'متوازن' : 'غير متوازن',
        kind: TrackingEventKind.entry,
        refId: e.id,
        orderHint: _seqSuffix(e.id) ?? 0,
      ));
    }

    // 3) الدفعات المرتبطة بالمستند — دخول/خروج الصناديق.
    for (final p in db.payments.where((p) => p.invoiceRef == docId)) {
      final incoming = p.direction.name == 'incoming';
      events.add(TrackingEvent(
        at: p.at,
        actor: p.actor,
        actionKey: incoming ? 'payment-incoming' : 'payment-outgoing',
        titleAr: incoming ? 'دفعة دخلة إلى الصندوق' : 'دفعة خارجة من الصندوق',
        detailAr:
            '${p.amountMinor} ${p.currencyCode} — ${p.registerId} • ${p.memo}',
        kind: TrackingEventKind.cash,
        refId: p.id,
        orderHint: _seqSuffix(p.id) ?? 0,
      ));
    }

    // 4) حركات المخزون المرتبطة بالمستند.
    for (final m in db.movements.where((m) => m.docRef == docId)) {
      final isOut = m.type.name == 'saleOut' || m.type.name == 'issueOut';
      events.add(TrackingEvent(
        at: m.at,
        actor: '-',
        actionKey: 'inventory-movement',
        titleAr: isOut ? 'خصم من المخزون' : 'إضافة إلى المخزون',
        detailAr: '${m.itemName} × ${m.qty} — التكلفة ${m.unitCostMinor}',
        kind: TrackingEventKind.inventory,
        refId: m.id,
        orderHint: _seqSuffix(m.id) ?? 0,
      ));
    }

    // 5) المستند العكسي — العكس يظهر على تايملاين الأصل وابنه معاً.
    for (final rv in db.reversalDocs.values) {
      if (rv.reversalOfId == docId) {
        events.add(TrackingEvent(
          at: rv.createdAt,
          actor: rv.createdBy,
          actionKey: 'document-reversed',
          titleAr: 'عكس المستند — مستند عكسي ${rv.id}',
          detailAr: 'السبب: ${rv.reason} • القيمة المعكوسة '
              '${rv.amountMinor} ${rv.currencyCode}',
          statusAr: 'معكوس',
          kind: TrackingEventKind.reversal,
          refId: rv.id,
          orderHint: _seqSuffix(rv.id) ?? 999999,
        ));
      }
    }

    // 6) المستندات المرتبطة — الأبناء تظهر بأحداثها على تايملاين الأب.
    for (final g in db.goodsReceipts.values.where((g) => g.poId == docId)) {
      events.add(TrackingEvent(
        at: g.receivedAt,
        actor: g.receivedBy,
        actionKey: 'goods-received',
        titleAr: 'سند استلام بضاعة ${g.id}',
        detailAr: 'القيمة المستلمة ${g.totalMinor} ${g.currencyCode}',
        kind: TrackingEventKind.status,
        refId: g.id,
        orderHint: _seqSuffix(g.id) ?? 0,
      ));
    }
    for (final si
        in db.supplierInvoices.values.where((s) => s.poId == docId)) {
      events.add(TrackingEvent(
        at: si.createdAt,
        actor: si.createdBy,
        actionKey: 'supplier-invoice-created',
        titleAr: 'فاتورة مورد ${si.id}',
        detailAr: 'الإجمالي ${si.totalMinor} ${si.currencyCode}',
        kind: TrackingEventKind.status,
        refId: si.id,
        orderHint: _seqSuffix(si.id) ?? 0,
      ));
    }
    for (final ret in db.saleReturns.where((r) => r.invoiceId == docId)) {
      events.add(TrackingEvent(
        at: ret.at,
        actor: ret.actor,
        actionKey: 'sale-return-posted',
        titleAr: 'مرتجع بيع ${ret.id}',
        detailAr: 'المردود ${ret.totalRevenueMinor} ${ret.currency}',
        kind: TrackingEventKind.status,
        refId: ret.id,
        orderHint: _seqSuffix(ret.id) ?? 0,
      ));
    }

    events.sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      if (byTime != 0) return byTime;
      // أولوية دلالية عند تساوي الطوابع الزمنية: الإنشاء ثم القيد ثم
      // الصندوق ثم الحالة/العكس ثم المخزون — ترتيب العملية الحقيقية.
      final byKind =
          _kindOrder(a.kind).compareTo(_kindOrder(b.kind));
      if (byKind != 0) return byKind;
      final byHint = a.orderHint.compareTo(b.orderHint);
      if (byHint != 0) return byHint;
      return a.actionKey.compareTo(b.actionKey);
    });
    return List.unmodifiable(events);
  }

  // ═══════════════════════════════════════════════════════════════════
  // المستندات المرتبطة — الأب/الابن
  // ═══════════════════════════════════════════════════════════════════

  /// مستندات مرتبطة قابلة للنقر — الأب أولاً ثم الأبناء ثم العكسي.
  List<RelatedDocRef> relatedDocs(String docId) {
    final refs = <RelatedDocRef>[];
    // أمر شراء: أب GRN وفاتورة المورد وابن لهما.
    for (final g in db.goodsReceipts.values.where((g) => g.poId == docId)) {
      refs.add(RelatedDocRef(
          isParent: false, docId: g.id, docTypeAr: 'سند استلام GRN'));
    }
    for (final si
        in db.supplierInvoices.values.where((s) => s.poId == docId)) {
      refs.add(RelatedDocRef(
          isParent: false,
          docId: si.id,
          docTypeAr: 'فاتورة مورد',
          statusAr: si.status.name == 'paid' ? 'مسددة' : 'غير مسددة'));
    }
    // GRN: أبوه أمر الشراء.
    final grn = db.goodsReceipts[docId];
    if (grn != null) {
      refs.insert(
        0,
        RelatedDocRef(isParent: true, docId: grn.poId, docTypeAr: 'أمر شراء'),
      );
    }
    // فاتورة مورد: أبوتها أمر الشراء وسند الاستلام.
    final si = db.supplierInvoices[docId];
    if (si != null) {
      refs.insert(
        0,
        RelatedDocRef(
            isParent: true, docId: si.grnId, docTypeAr: 'سند استلام GRN'),
      );
      refs.insert(
        0,
        RelatedDocRef(isParent: true, docId: si.poId, docTypeAr: 'أمر شراء'),
      );
    }
    // فاتورة بيع: ابنها المرتجعات والمستند العكسي.
    for (final ret in db.saleReturns.where((r) => r.invoiceId == docId)) {
      refs.add(RelatedDocRef(
          isParent: false,
          docId: ret.id,
          docTypeAr: 'مرتجع بيع',
          statusAr: 'مرتجع'));
    }
    final rv = db.reversalDocs.values
        .where((r) => r.reversalOfId == docId)
        .firstOrNull;
    if (rv != null) {
      refs.add(RelatedDocRef(
          isParent: false,
          docId: rv.id,
          docTypeAr: 'مستند عكسي',
          statusAr: 'عكس ${rv.originalDocType}'));
    }
    // المستند العكسي نفسه: أصله أب له.
    final asReversal = db.reversalDocs[docId];
    if (asReversal != null) {
      refs.insert(
        0,
        RelatedDocRef(
            isParent: true, docId: asReversal.reversalOfId, docTypeAr: 'الأصل المعكوس'),
      );
    }
    return List.unmodifiable(refs);
  }

  // ═══════════════════════════════════════════════════════════════════
  // دورة P2P المرئية — [مسودة]→[معتمد]→[مستلم]→[مفوتر]→[مسدد]
  // ═══════════════════════════════════════════════════════════════════

  /// مراحل أمر الشراء الخمس — كل مرحلة تُفعَّل عند إتمامها مع من قام بها
  /// والوقت، والمسددة تُشتق من حالة فاتورة المورد المرتبطة.
  List<P2pStage> p2pStages(String poId) {
    final po = db.purchaseOrders[poId];
    if (po == null) return const [];
    final stages = <P2pStage>[];

    // 1) مسودة — الإنشاء دائماً.
    stages.add(P2pStage(
      titleAr: 'مسودة',
      done: true,
      actor: po.createdBy,
      at: po.createdAt,
    ));

    // 2) معتمد — من قام به والوقت من أمر الشراء نفسه.
    final approved = po.status.name != 'draft';
    stages.add(P2pStage(
      titleAr: 'معتمد',
      done: approved,
      actor: po.approvedBy ?? '-',
      at: po.approvedAt,
    ));

    // 3) مستلم — من سند الاستلام.
    final grns = db.goodsReceipts.values
        .where((g) => g.poId == poId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    if (grns.isNotEmpty) {
      final g = grns.last;
      stages.add(P2pStage(
        titleAr: 'مستلم',
        done: true,
        actor: g.receivedBy,
        at: g.receivedAt,
      ));
    } else {
      stages.add(const P2pStage(titleAr: 'مستلم', done: false));
    }

    // 4) مفوتر — من فاتورة المورد المرتبطة.
    final sis = db.supplierInvoices.values
        .where((s) => s.poId == poId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    if (sis.isNotEmpty) {
      final si = sis.last;
      stages.add(P2pStage(
        titleAr: 'مفوتر',
        done: true,
        actor: si.createdBy,
        at: si.createdAt,
      ));
      // 5) مسدد — حالة الفاتورة نفسها ووقت سطر تدقيق السداد.
      final paid = si.status.name == 'paid';
      if (paid) {
        final paidRows = db.audit.rows.where((r) =>
            r.action == 'supplier-invoice-paid' && r.docRef == si.id);
        final last = paidRows.isEmpty ? null : paidRows.last;
        stages.add(P2pStage(
          titleAr: 'مسدد',
          done: true,
          actor: last?.actor ?? si.createdBy,
          at: last?.at ?? si.createdAt,
        ));
      } else {
        stages.add(const P2pStage(titleAr: 'مسدد', done: false));
      }
    } else {
      stages.add(const P2pStage(titleAr: 'مفوتر', done: false));
      stages.add(const P2pStage(titleAr: 'مسدد', done: false));
    }
    return List.unmodifiable(stages);
  }

  /// المطابقة الثلاثية لأمر شراء مستلم ومفوتر — null إن لم تكتمل العناصر.
  /// التنبيه الأحمر يعرض فوارق [MatchIssue] بالوحدات الصغرى (Int) حصراً.
  ThreeWayMatchResult? threeWayForPo(String poId) {
    final po = db.purchaseOrders[poId];
    if (po == null) return null;
    final grns = db.goodsReceipts.values
        .where((g) => g.poId == poId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    if (grns.isEmpty) return null;
    final grn = grns.last;
    final sis = db.supplierInvoices.values
        .where((s) => s.poId == poId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final declared =
        sis.isEmpty ? grn.totalMinor : sis.last.totalMinor;
    return ThreeWayMatcher.match(
      po: po,
      grn: grn,
      declaredInvoiceTotalMinor: declared,
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // تايملاين الموظف — سجل الإجراءات الموحد
  // ═══════════════════════════════════════════════════════════════════

  /// تاريخ إجراءات موظف: تعيين، تعديل راتب/بيانات، حضور، إجازة، سلفة،
  /// مسير رواتب، تعطيل — من صفوف التدقيق التي يحمل مرجعها أو كيانُها
  /// معرّفه (docRef = employeeId أو payload['employeeId']).
  List<TrackingEvent> employeeEvents(String employeeId) {
    final events = <TrackingEvent>[];
    for (final row in db.audit.rows) {
      final inPayload = row.payload['employeeId'] == employeeId;
      final isSubject = row.docRef == employeeId;
      // دفعات المسيور تحمل docRef = PAYROLL-<id> وتذيل المذكرة بالموظف.
      final inMemo =
          (row.payload['memo'] as String?)?.contains(employeeId) ?? false;
      if (!isSubject && !inPayload && !inMemo) continue;
      events.add(TrackingEvent(
        at: row.at,
        actor: row.actor,
        actionKey: row.action,
        titleAr: hrActionTitleAr(row.action),
        detailAr: _hrDetailAr(row.payload, row.action),
        kind: TrackingEventKind.hr,
        refId: row.docRef,
        orderHint: row.seq,
      ));
    }
    events.sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      if (byTime != 0) return byTime;
      return a.orderHint.compareTo(b.orderHint);
    });
    return List.unmodifiable(events);
  }

  // ═══════════════════════════════════════════════════════════════════
  // التسميات العربية الموحدة للأحداث
  // ═══════════════════════════════════════════════════════════════════

  /// عنوان عربي لكل مفتاح حدث تدقيق معروف — والمجهول يعرض مفتاحه كما هو.
  static String actionTitleAr(String action) => switch (action) {
        'sale-cash' => 'إنشاء فاتورة بيع نقدية',
        'sale-credit' => 'إنشاء فاتورة بيع آجلة',
        'invoice-settled' => 'تحصيل الفاتورة الآجلة',
        'sale-return-posted' => 'ترحيل مرتجع بيع',
        'purchase-order-created' => 'إنشاء أمر الشراء (مسودة)',
        'purchase-order-approved' => 'اعتماد أمر الشراء',
        'purchase-order-cancelled' => 'إلغاء أمر الشراء',
        'goods-received' => 'استلام البضاعة (GRN)',
        'supplier-invoice-created' => 'إنشاء فاتورة المورد',
        'supplier-invoice-paid' => 'سداد فاتورة المورد',
        'direct-purchase-created' => 'إنشاء فاتورة شراء مباشر',
        'direct-purchase-settled' => 'سداد فاتورة الشراء المباشر',
        'document-reversed' => 'عكس المستند',
        'payment-incoming' => 'دفعة دخلة إلى الصندوق',
        'payment-outgoing' => 'دفعة خارجة من الصندوق',
        'cash-register-created' => 'إنشاء صندوق نقدي',
        'cash-deposit' => 'إيداع في صندوق',
        'cash-withdrawal' => 'سحب من صندوق',
        'expense-voucher-created' => 'سند صرف مصروفات',
        'period-closed' => 'إقفال الفترة المحاسبية',
        'period-reopened' => 'إعادة فتح الفترة',
        'inventory-receive' => 'إدخال مخزون',
        _ => action,
      };

  /// عنوان عربي لحدث موارد بشرية.
  static String hrActionTitleAr(String action) => switch (action) {
        'employee-created' => 'تعيين الموظف',
        'employee-updated' => 'تعديل بيانات الموظف',
        'employee-deactivated' => 'تعطيل الموظف',
        'attendance-recorded' => 'تسجيل حضور (يومي)',
        'attendance-checkin' => 'بصمة حضور — دخول',
        'attendance-checkout' => 'بصمة حضور — خروج',
        'absence-recorded' => 'تسجيل غياب',
        'leave-approved' => 'اعتماد إجازة',
        'leave-cancelled' => 'إلغاء إجازة',
        'employee-advance-given' => 'صرف سلفة على الراتب',
        'payroll-run' => 'تنفيذ مسير رواتب',
        'payroll-batch-run' => 'تنفيذ مسيور رواتب شهرية',
        'payment-outgoing' => 'صرف نقدي من الصندوق',
        'payment-incoming' => 'دفعة دخلة إلى الصندوق',
        _ => actionTitleAr(action),
      };

  // ── تفاصيل عربية موجزة من حويصلات التدقيق ──

  static String _auditDetailAr(Map<String, Object?> payload, String action) {
    final total = payload['totalMinor'];
    final currency = payload['currencyCode'];
    if (total is int && total > 0) {
      return 'القيمة $total ${currency ?? ''}'.trim();
    }
    if (action == 'document-reversed') {
      final reason = payload['reason'];
      if (reason is String) return 'السبب: $reason';
    }
    return '';
  }

  static String _hrDetailAr(Map<String, Object?> payload, String action) {
    switch (action) {
      case 'payroll-run':
      case 'payroll-batch-run':
        final period = payload['period'];
        final net = payload['netMinor'];
        return 'الصافي $net ل.س${period == null ? '' : ' — الفترة $period'}';
      case 'employee-advance-given':
        final amount = payload['amountMinor'];
        final months = payload['installments'];
        return 'القيمة $amount ل.س${months == null ? '' : ' — تقسيط $months أشهر'}';
      case 'leave-approved':
        final days = payload['days'];
        return 'الأيام: $days';
      case 'absence-recorded':
        final day = payload['day'];
        return 'اليوم: $day';
      case 'employee-updated':
        final salary = payload['baseSalaryMinor'];
        return salary == null ? '' : 'الراتب الأساسي: $salary ل.س';
      default:
        return '';
    }
  }

  // ── أدوات ──

  /// الأولوية الدلالية للنوع عند تساوي الزمن — ترتيب العملية المالية
  /// الحقيقية: إنشاء ← قيد ← صندوق/دفعات ← حالة/عكس ← مخزون.
  static int _kindOrder(TrackingEventKind kind) => switch (kind) {
        TrackingEventKind.create => 0,
        TrackingEventKind.entry => 1,
        TrackingEventKind.hr => 1,
        TrackingEventKind.cash => 2,
        TrackingEventKind.payment => 2,
        TrackingEventKind.reversal => 3,
        TrackingEventKind.status => 3,
        TrackingEventKind.inventory => 4,
        TrackingEventKind.other => 5,
      };

  static TrackingEventKind _kindOfAction(String action) {
    if (action == 'document-reversed') return TrackingEventKind.reversal;
    if (action.startsWith('payment-')) return TrackingEventKind.cash;
    if (action.startsWith('inventory-')) return TrackingEventKind.inventory;
    if (action.startsWith('sale-') ||
        action.startsWith('purchase-order-') ||
        action.startsWith('goods-') ||
        action.startsWith('supplier-') ||
        action.startsWith('direct-purchase-') ||
        action.startsWith('invoice-')) {
      return TrackingEventKind.create;
    }
    return TrackingEventKind.other;
  }

  static int? _seqSuffix(String id) {
    final match = RegExp(r'(\d+)$').firstMatch(id);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }
}
