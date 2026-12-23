/// شاشة تفاصيل المستند الموحدة — من أي قائمة مستندات النقر يفتح Bottom
/// Sheet واسعة فيها (7.1.0):
/// • رأس المستند: الرقم + الحالة (Chip ملونة) + الإجمالي + التاريخ.
/// • بطاقة «المستندات المرتبطة»: روابط قابلة للنقر (الأب/الابن).
/// • بطاقة «القيود المحاسبية»: قيود الإنشاء والسداد والعكس المرتبطة.
/// • بطاقة «سجل الأحداث»: التايملاين الموحد (DocumentTimeline).
/// • بطاقة دورة P2P المرئية لأوامر الشراء + تنبيه المطابقة الثلاثية.
/// • أزرار الإجراءات حسب الحالة والصلاحية: تسجيل دفعة، عكس (بسبب
///   إلزامي وللمدير حصراً)، عرض القيد، سجل التدقيق، طباعة، مشاركة،
///   وتعديل مرفوض بالبناء («استخدم عكس المستند بدلاً من التعديل»).
///
/// عرضية حصراً — كل الكتابة تمر حصراً عبر خدمات النواة داخل runOp.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import 'app_confirm_dialog.dart';
import 'app_ui.dart';
import 'document_timeline.dart';

// ═══════════════════════════════════════════════════════════════════════
// بوابة الدخول الموحدة — تكتشف نوع المستند من معرّفه وتفتح التفاصيل
// ═══════════════════════════════════════════════════════════════════════

/// يفتح تفاصيل أي مستند بمعرّفه — يُستخدم من قوائم المستندات ومن روابط
/// «المستندات المرتبطة» ومن زر «المستند الأصلي» في القيود. المعرّفات
/// غير المعروفة تفتح تفاصيل بобытиها من سجل التدقيق حصراً.
void openDocDetails(
  BuildContext context,
  AppState state,
  String docId, {
  List<AppAction>? extraActions,
}) {
  final header = _resolveHeader(state, docId);
  AppSheet.show<void>(
    context,
    title: 'تفاصيل المستند ${header.id}',
    initialHeight: 0.85,
    builder: (ctx) => _DocDetailsBody(
      state: state,
      header: header,
      extraActions: extraActions ?? const [],
    ),
  );
}

/// رأس المستند الموحد — الحقول المشتركة لكل الأنواع.
class _DocHeader {
  final String id;
  final String typeAr;
  final String statusAr;
  final Color statusColor;
  final int? totalMinor;
  final String? currency;
  final DateTime? date;
  final String subtitleAr;

  const _DocHeader({
    required this.id,
    required this.typeAr,
    required this.statusAr,
    required this.statusColor,
    this.totalMinor,
    this.currency,
    this.date,
    this.subtitleAr = '',
  });
}

/// اكتشاف نوع المستند وبناء رأسه من جداول النواة نفسها — قراءة حصراً.
_DocHeader _resolveHeader(AppState state, String docId) {
  final db = state.db;
  final reversed = state.reversals.isReversed(docId);
  final rv = state.reversals.reversalOf(docId);

  // فاتورة بيع.
  final inv = db.salesInvoices[docId];
  if (inv != null) {
    return _DocHeader(
      id: inv.id,
      typeAr: 'فاتورة بيع',
      statusAr: reversed
          ? 'معكوسة'
          : switch (inv.status) {
                SalesInvoiceStatus.paid => 'مسددة كاملة',
                SalesInvoiceStatus.credit => 'آجلة',
                SalesInvoiceStatus.voided => 'ملغاة',
              },
      statusColor: reversed
          ? Colors.deepPurple
          : switch (inv.status) {
                SalesInvoiceStatus.paid => Colors.green,
                SalesInvoiceStatus.credit => Colors.orange,
                SalesInvoiceStatus.voided => Colors.grey,
              },
      totalMinor: inv.totalMinor,
      currency: inv.currencyCode,
      date: inv.createdAt,
      subtitleAr: 'العميل: ${inv.customerId ?? "بيع نقدي"} • '
          'الصندوق: ${inv.registerId ?? "—"}',
    );
  }
  // أمر شراء.
  final po = db.purchaseOrders[docId];
  if (po != null) {
    return _DocHeader(
      id: po.id,
      typeAr: 'أمر شراء',
      statusAr: switch (po.status) {
        PurchaseOrderStatus.draft => 'مسودة',
        PurchaseOrderStatus.approved => 'معتمد',
        PurchaseOrderStatus.received => 'مستلم',
        PurchaseOrderStatus.invoiced => 'مفوتر',
        PurchaseOrderStatus.cancelled => 'ملغي',
      },
      statusColor: switch (po.status) {
        PurchaseOrderStatus.draft => Colors.grey,
        PurchaseOrderStatus.approved => Colors.blue,
        PurchaseOrderStatus.received => Colors.purple,
        PurchaseOrderStatus.invoiced => Colors.teal,
        PurchaseOrderStatus.cancelled => Colors.red,
      },
      totalMinor: po.totalMinor,
      currency: po.currencyCode,
      date: po.createdAt,
      subtitleAr: 'المورد: ${po.supplierId}',
    );
  }
  // سند استلام.
  final grn = db.goodsReceipts[docId];
  if (grn != null) {
    return _DocHeader(
      id: grn.id,
      typeAr: 'سند استلام بضاعة (GRN)',
      statusAr: 'مستلم',
      statusColor: Colors.purple,
      totalMinor: grn.totalMinor,
      currency: grn.currencyCode,
      date: grn.receivedAt,
      subtitleAr: 'أمر الشراء: ${grn.poId}',
    );
  }
  // فاتورة مورد.
  final si = db.supplierInvoices[docId];
  if (si != null) {
    return _DocHeader(
      id: si.id,
      typeAr: 'فاتورة مورد',
      statusAr: reversed
          ? 'معكوسة'
          : switch (si.status) {
                SupplierInvoiceStatus.unpaid => 'غير مسددة',
                SupplierInvoiceStatus.partial => 'سداد جزئي',
                SupplierInvoiceStatus.paid => 'مسددة',
              },
      statusColor: reversed
          ? Colors.deepPurple
          : switch (si.status) {
                SupplierInvoiceStatus.unpaid => Colors.orange,
                SupplierInvoiceStatus.partial => Colors.amber,
                SupplierInvoiceStatus.paid => Colors.green,
              },
      totalMinor: si.totalMinor,
      currency: si.currencyCode,
      date: si.createdAt,
      subtitleAr: 'المورد: ${si.supplierId} • أمر الشراء: ${si.poId}',
    );
  }
  // شراء مباشر.
  final dp = db.directPurchaseInvoices[docId];
  if (dp != null) {
    return _DocHeader(
      id: dp.id,
      typeAr: 'فاتورة شراء مباشر',
      statusAr: reversed ? 'معكوسة' : 'مرحّلة',
      statusColor: reversed ? Colors.deepPurple : Colors.teal,
      totalMinor: dp.totalMinor,
      currency: dp.currencyCode,
      date: dp.createdAt,
      subtitleAr: 'المورد: ${dp.supplierId}',
    );
  }
  // مرتجع بيع.
  final ret = db.saleReturns.where((r) => r.id == docId).firstOrNull;
  if (ret != null) {
    return _DocHeader(
      id: ret.id,
      typeAr: 'مرتجع بيع',
      statusAr: reversed ? 'معكوس' : 'مرحّل',
      statusColor: reversed ? Colors.deepPurple : Colors.brown,
      totalMinor: ret.totalRevenueMinor,
      currency: ret.currency,
      date: ret.at,
      subtitleAr: 'الفاتورة الأصلية: ${ret.invoiceId}',
    );
  }
  // سند صندوق (سند مصروفات).
  final voucher = db.expenseVouchers.where((v) => v.id == docId).firstOrNull;
  if (voucher != null) {
    return _DocHeader(
      id: voucher.id,
      typeAr: 'سند صندوق (مصروفات)',
      statusAr: reversed ? 'معكوس' : 'مرحّل',
      statusColor: reversed ? Colors.deepPurple : Colors.redAccent,
      totalMinor: voucher.amountMinor,
      currency: voucher.currency,
      date: voucher.at,
      subtitleAr: 'الصندوق: ${voucher.registerId} • ${voucher.category}',
    );
  }
  // قيد يومية.
  final entry = db.journalEntries.where((e) => e.id == docId).firstOrNull;
  if (entry != null) {
    final balanced = entry.totalDebitMinor == entry.totalCreditMinor;
    return _DocHeader(
      id: entry.id,
      typeAr: 'قيد يومية',
      statusAr: balanced ? 'متوازن' : 'غير متوازن',
      statusColor: balanced ? Colors.green : Colors.red,
      totalMinor: entry.totalDebitMinor,
      currency: db.baseCurrencyCode,
      date: entry.at,
      subtitleAr: 'صاحب القيد: ${entry.docId} (${entry.docType})',
    );
  }
  // مستند عكسي.
  final reversal = db.reversalDocs[docId];
  if (reversal != null) {
    return _DocHeader(
      id: reversal.id,
      typeAr: 'مستند عكسي',
      statusAr: 'عكس ${reversal.originalDocType}',
      statusColor: Colors.deepPurple,
      totalMinor: reversal.amountMinor,
      currency: reversal.currencyCode,
      date: reversal.createdAt,
      subtitleAr: 'الأصل: ${reversal.reversalOfId} • السبب: ${reversal.reason}',
    );
  }
  // معرف غير معروف — تفاصيل الأحداث من التدقيق حصراً.
  return _DocHeader(
    id: docId,
    typeAr: 'مستند',
    statusAr: '—',
    statusColor: Colors.grey,
    subtitleAr: reversed && rv != null ? 'معكوس بمستند ${rv.id}' : '',
  );
}

// ═══════════════════════════════════════════════════════════════════════
// جسم التفاصيل الموحد
// ═══════════════════════════════════════════════════════════════════════

class _DocDetailsBody extends StatelessWidget {
  final AppState state;
  final _DocHeader header;
  final List<AppAction> extraActions;

  const _DocDetailsBody({
    required this.state,
    required this.header,
    required this.extraActions,
  });

  @override
  Widget build(BuildContext context) {
    final db = state.db;
    final entries = state.tracking.entriesForDoc(header.id);
    final events = state.tracking.eventsForDocument(header.id);
    final related = state.tracking.relatedDocs(header.id);
    final isPo = db.purchaseOrders.containsKey(header.id);
    final match = isPo ? state.tracking.threeWayForPo(header.id) : null;
    final canReverse = Rbac.has(state.session, Permission.voidInvoice) &&
        _reversalTargetType(header.id) != null &&
        !state.reversals.isReversed(header.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── الرأس: الرقم + الحالة + الإجمالي + التاريخ ──
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: header.statusColor.withOpacity(0.07),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: header.statusColor.withOpacity(0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${header.typeAr} — ${header.id}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: header.statusColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      header.statusAr,
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: header.statusColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (header.totalMinor != null)
                Text(
                  'الإجمالي: ${MoneyInput.format(header.totalMinor!)} '
                  '${header.currency ?? ""}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold),
                ),
              if (header.date != null)
                Text(
                  'التاريخ: ${header.date!.toLocal().toString().substring(0, 19)}',
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
              if (header.subtitleAr.isNotEmpty)
                Text(
                  header.subtitleAr,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── دورة P2P المرئية لأوامر الشراء + تنبيه المطابقة الثلاثية ──
        if (isPo) ...[
          P2pCycleWidget(
            stages: state.tracking.p2pStages(header.id),
            match: match,
          ),
          const SizedBox(height: 10),
        ],

        // ── بطاقة المستندات المرتبطة (الأب/الابن) ──
        if (related.isNotEmpty) ...[
          Text('المستندات المرتبطة',
              style: _cardTitleStyle(context)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final r in related)
                ActionChip(
                  key: ValueKey('related-${r.docId}'),
                  avatar: Icon(
                    r.isParent ? Icons.link : Icons.call_missed_outgoing,
                    size: 15,
                    color: r.isParent ? Colors.blue : Colors.teal,
                  ),
                  label: Text(
                    '${r.isParent ? "أب" : "ابن"}: ${r.docTypeAr} ${r.docId}'
                    '${r.statusAr.isEmpty ? "" : " (${r.statusAr})"}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: () => openDocDetails(context, state, r.docId),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        // ── بطاقة القيود المحاسبية ──
        Text('القيود المحاسبية (${entries.length})',
            style: _cardTitleStyle(context)),
        const SizedBox(height: 4),
        if (entries.isEmpty)
          const Text('لا قيود مرتبطة بهذا المستند.',
              style: TextStyle(fontSize: 12, color: Colors.black54))
        else
          ...[
            for (final e in entries)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                key: ValueKey('entry-row-${e.id}'),
                leading: Icon(
                  e.totalDebitMinor == e.totalCreditMinor
                      ? Icons.check_circle_outline
                      : Icons.error_outline,
                  size: 18,
                  color: e.totalDebitMinor == e.totalCreditMinor
                      ? Colors.green
                      : Colors.red,
                ),
                title: Text(
                  '${e.id} — ${e.docType}',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  'مدين ${MoneyInput.format(e.totalDebitMinor)} • '
                  'دائن ${MoneyInput.format(e.totalCreditMinor)}',
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: const Icon(Icons.chevron_left, size: 18),
                onTap: () => openJournalEntrySheet(context, state, e.id),
              ),
            const SizedBox(height: 4),
          ],

        // ── بطاقة سجل الأحداث (التايملاين) ──
        const Divider(height: 18),
        DocumentTimeline(
          events: events,
          title: 'سجل الأحداث',
          onEventTap: (e) {
            // النقر على قيد يفتح نافذة القيد، وعلى مستند عكسي يفتح تفاصيله.
            final ref = e.refId ?? '';
            if (ref.startsWith('JE-')) {
              openJournalEntrySheet(context, state, ref);
            } else if (ref.startsWith('RV-')) {
              openDocDetails(context, state, ref);
            }
          },
        ),
        const Divider(height: 18),

        // ── أزرار الإجراءات حسب الحالة والصلاحية ──
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.end,
          children: [
            if (entries.isNotEmpty)
              OutlinedButton.icon(
                key: const ValueKey('view-entry-btn'),
                onPressed: () =>
                    openJournalEntrySheet(context, state, entries.first.id),
                icon: const Icon(Icons.account_balance, size: 16),
                label: const Text('عرض القيد'),
              ),
            OutlinedButton.icon(
              key: const ValueKey('audit-log-btn'),
              onPressed: () => openDocAuditSheet(context, state, header.id),
              icon: const Icon(Icons.fact_check_outlined, size: 16),
              label: const Text('سجل التدقيق'),
            ),
            ..._typedActions(context),
            if (canReverse)
              FilledButton.icon(
                key: const ValueKey('reverse-btn'),
                style: FilledButton.styleFrom(
                    backgroundColor: Colors.red.shade700),
                onPressed: () =>
                    _showReverseDialog(context, header.id, header.typeAr),
                icon: const Icon(Icons.undo, size: 16),
                label: const Text('عكس'),
              ),
            if (_reversalTargetType(header.id) != null)
              OutlinedButton.icon(
                key: const ValueKey('edit-guard-btn'),
                onPressed: () {
                  final result = state.runOp('edit-posted-document', () {
                    state.reversals.assertEditable(
                      session: state.session,
                      docId: header.id,
                    );
                    return 'قابل للتعديل';
                  });
                  showSnack(context, result.message, ok: result.ok);
                },
                icon: const Icon(Icons.edit_off, size: 16),
                label: const Text('تعديل'),
              ),
            OutlinedButton.icon(
              onPressed: () =>
                  _showPrintView(context, state, header),
              icon: const Icon(Icons.print_outlined, size: 16),
              label: const Text('طباعة'),
            ),
            OutlinedButton.icon(
              onPressed: () {
                final text = _docTextFor(state, header);
                Clipboard.setData(ClipboardData(text: text));
                showSnack(context, 'نُسخ نص المستند للمشاركة', ok: true);
              },
              icon: const Icon(Icons.share_outlined, size: 16),
              label: const Text('مشاركة'),
            ),
            for (final a in extraActions)
              OutlinedButton.icon(
                key: ValueKey('extra-${a.label}'),
                onPressed: a.onTap,
                icon: Icon(a.icon, size: 16, color: a.color),
                label: Text(a.label,
                    style: TextStyle(color: a.color, fontSize: 12)),
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  TextStyle _cardTitleStyle(BuildContext context) => Theme.of(context)
          .textTheme
          .titleSmall
          ?.copyWith(fontWeight: FontWeight.bold) ??
      const TextStyle(fontSize: 14, fontWeight: FontWeight.bold);

  /// إجراءات الدفع حسب نوع المستند وحالته — تسجيل دفعة للفاتورة الآجلة
  /// أو فاتورة المورد غير المسددة، عبر خدمات النواة حصراً.
  List<Widget> _typedActions(BuildContext context) {
    final db = state.db;
    final docId = header.id;
    final canSettle = Rbac.has(state.session, Permission.settlePayment);
    final actions = <Widget>[];
    final inv = db.salesInvoices[docId];
    if (inv != null &&
        inv.status == SalesInvoiceStatus.credit &&
        canSettle &&
        !state.reversals.isReversed(docId)) {
      actions.add(FilledButton.icon(
        key: const ValueKey('pay-invoice-btn'),
        onPressed: () => _showRegisterPicker(
          context,
          title: 'تحصيل الفاتورة الآجلة ${inv.id}',
          confirm: (registerId) => state.runOp('settle-credit-invoice', () {
            final paid = state.sales.paySalesInvoice(
              session: state.session,
              invoiceId: inv.id,
              registerId: registerId,
              at: DateTime.now().toUtc(),
            );
            return 'حُصّلت ${paid.id} كاملة';
          }),
        ),
        icon: const Icon(Icons.payments, size: 16),
        label: const Text('تسجيل دفعة'),
      ));
    }
    final si = db.supplierInvoices[docId];
    if (si != null &&
        si.status != SupplierInvoiceStatus.paid &&
        canSettle &&
        !state.reversals.isReversed(docId)) {
      actions.add(FilledButton.icon(
        key: const ValueKey('pay-supplier-btn'),
        onPressed: () => _showRegisterPicker(
          context,
          title: 'سداد فاتورة المورد ${si.id}',
          confirm: (registerId) => state.runOp('pay-supplier', () {
            final paid = state.purchases.paySupplierInvoice(
              session: state.session,
              invoiceId: si.id,
              registerId: registerId,
              at: DateTime.now().toUtc(),
            );
            return 'سُددت ${paid.id} كاملة';
          }),
        ),
        icon: const Icon(Icons.payments, size: 16),
        label: const Text('تسجيل دفعة'),
      ));
    }
    return actions;
  }

  /// منتقي الصندوق الموحد لتسجيل الدفعات — يغلق نفسه ثم ينفّذ عبر runOp
  /// ويعرض النتيجة SnackBar موحداً.
  void _showRegisterPicker(
    BuildContext context, {
    required String title,
    required ({bool ok, String message}) Function(String registerId) confirm,
  }) {
    final registers = state.registers;
    AppSheet.show<void>(
      context,
      title: title,
      initialHeight: 0.5,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (registers.isEmpty)
            const Text('لا صناديق نشطة — أنشئ صندوقاً أولاً.',
                style: TextStyle(color: Colors.red))
          else
            for (final r in registers)
              ListTile(
                dense: true,
                leading: Icon(
                  r.currencyCode == 'USD'
                      ? Icons.attach_money
                      : Icons.payments,
                  color: Colors.blue.shade700,
                ),
                title: Text('${r.name} (${r.currencyCode})'),
                subtitle: Text('الرصيد: ${MoneyInput.format(r.balanceMinor)}'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  // السداد حرَج (7.3.0+77): حوار التأكيد الموحد قبل أي
                  // كتابة — الإلغاء لا يحرك صندوقاً ولا قيداً.
                  final ok = await AppConfirmDialog.show(
                    context,
                    title: 'تأكيد السداد من الصندوق',
                    message: 'سيُسجَّل السداد من الصندوق «${r.name} '
                        '(${r.currencyCode})» بقيد متوازن.',
                    details: 'الأثر: خروج نقدي من ${r.name} + إغلاق الذمة '
                        'بقيد متوازن + سطر في سجل التدقيق.',
                    confirmLabel: 'تأكيد السداد',
                    danger: true,
                  );
                  if (!ok || !context.mounted) return;
                  final result = confirm(r.id);
                  showSnack(context, result.message, ok: result.ok);
                },
              ),
        ],
      ),
    );
  }

  /// حوار العكس — السبب إلزامي، والمدير حصراً (البوابة في الخدمة أيضاً):
  /// ينشئ مستنداً عكسياً مرتبطاً بالأصل ويقلب القيود ويعيد المخزون
  /// والصندوق والذمم بالعكس عبر خدمة النواة داخل معاملة ذرّية.
  void _showReverseDialog(
      BuildContext context, String docId, String typeAr) {
    final reasonCtrl = TextEditingController();
    AppSheet.show<void>(
      context,
      title: 'عكس المستند $docId',
      initialHeight: 0.5,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'سيُنشأ مستند عكسي مرتبط بـ $docId وتُقلب قيوده ويعود أثر '
            'المخزون والصندوق والذمم بالعكس، وسيُعلَّم الأصل «معكوساً» '
            'بلا حذف ولا تعديل.',
            style: const TextStyle(fontSize: 12, height: 1.5),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('reverse-reason'),
            controller: reasonCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'سبب العكس (إلزامي)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء'),
              ),
              FilledButton.icon(
                key: const ValueKey('reverse-confirm'),
                style: FilledButton.styleFrom(
                    backgroundColor: Colors.red.shade700),
                onPressed: () {
                  final reason = reasonCtrl.text.trim();
                  if (reason.isEmpty) {
                    showSnack(context, 'سبب العكس إلزامي', ok: false);
                    return;
                  }
                  Navigator.of(ctx).pop();
                  final result = state.runOp('reverse-document', () {
                    final rv = _dispatchReverse(docId, reason);
                    return 'أُنشئ المستند العكسي ${rv.id} — عُكس $docId '
                        'وضُوّن السبب في سجل التدقيق';
                  });
                  showSnack(context, result.message, ok: result.ok);
                },
                icon: const Icon(Icons.undo, size: 16),
                label: const Text('تنفيذ العكس'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// توجيه العكس لخدمة النواة الصحيحة حسب نوع المستند — null لغير القابل.
  ReversalDocState _dispatchReverse(String docId, String reason) {
    switch (_reversalTargetType(docId)) {
      case 'sales-invoice':
        return state.reversals.reverseSalesInvoice(
          session: state.session,
          invoiceId: docId,
          reason: reason,
          at: DateTime.now().toUtc(),
        );
      case 'supplier-invoice':
        return state.reversals.reverseSupplierInvoice(
          session: state.session,
          invoiceId: docId,
          reason: reason,
          at: DateTime.now().toUtc(),
        );
      case 'direct-purchase':
        return state.reversals.reverseDirectPurchase(
          session: state.session,
          invoiceId: docId,
          reason: reason,
          at: DateTime.now().toUtc(),
        );
      case 'sale-return':
        return state.reversals.reverseSaleReturn(
          session: state.session,
          returnId: docId,
          reason: reason,
          at: DateTime.now().toUtc(),
        );
      case 'cash-voucher':
        return state.reversals.reverseCashVoucher(
          session: state.session,
          voucherId: docId,
          reason: reason,
          at: DateTime.now().toUtc(),
        );
      case 'journal-entry':
        return state.reversals.reverseJournalEntry(
          session: state.session,
          entryId: docId,
          reason: reason,
          at: DateTime.now().toUtc(),
        );
      default:
        throw StateError('هذا المستند غير قابل للعكس ($docId)');
    }
  }

  /// نافذة الطباعة — نص المستند المنسق في نافذة قابلة للتحديد والنسخ.
  void _showPrintView(BuildContext context, AppState state, _DocHeader h) {
    AppSheet.show<void>(
      context,
      title: 'طباعة ${h.id}',
      initialHeight: 0.7,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  _docTextFor(state, h),
                  style: const TextStyle(fontSize: 11, height: 1.6),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إغلاق'),
              ),
              FilledButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _docTextFor(state, h)));
                  showSnack(context, 'نُسخ نص المستند', ok: true);
                },
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('نسخ النص'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// أدوات مشتركة
// ═══════════════════════════════════════════════════════════════════════

/// نوع العكس الهدف من بادئة المعرّف — null لغير القابل للعكس.
String? _reversalTargetType(String docId) {
  if (docId.startsWith('INV-')) return 'sales-invoice';
  if (docId.startsWith('SI-')) return 'supplier-invoice';
  if (docId.startsWith('DP-')) return 'direct-purchase';
  if (docId.startsWith('RET-')) return 'sale-return';
  if (docId.startsWith('EX-')) return 'cash-voucher';
  if (docId.startsWith('JE-')) return 'journal-entry';
  return null;
}

/// نافذة القيد الموحدة — سطور القيد (الحساب، مدين، دائن، فرع، مستودع)
/// + التوازن + زر «المستند الأصلي» يقفز للمستند صاحب القيد (7.1.0).
void openJournalEntrySheet(
    BuildContext context, AppState state, String entryId) {
  final entry =
      state.db.journalEntries.where((e) => e.id == entryId).firstOrNull;
  if (entry == null) {
    showSnack(context, 'القيد غير موجود ($entryId)', ok: false);
    return;
  }
  final balanced =
      entry.totalDebitMinor == entry.totalCreditMinor;
  AppSheet.show<void>(
    context,
    title: 'القيد ${entry.id} — ${entry.docType}',
    initialHeight: 0.72,
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'التاريخ: ${entry.at.toLocal().toString().substring(0, 19)}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: balanced
                    ? Colors.green.withOpacity(0.12)
                    : Colors.red.withOpacity(0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                balanced ? 'متوازن' : 'غير متوازن',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: balanced ? Colors.green : Colors.red),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text('صاحب القيد: ${entry.docId}',
            style: const TextStyle(fontSize: 12, color: Colors.black54)),
        const Divider(height: 14),
        // رأس الأعمدة — جدول بسيط بأربعة أعمدة ثابتة بلا فيض.
        const Row(
          children: [
            Expanded(child: Text('الحساب',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
            SizedBox(
                width: 72,
                child: Text('مدين',
                    textAlign: TextAlign.end,
                    style:
                        TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
            SizedBox(
                width: 72,
                child: Text('دائن',
                    textAlign: TextAlign.end,
                    style:
                        TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
          ],
        ),
        const Divider(height: 8),
        for (final line in entry.lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(line.account,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12)),
                      Text('فرع ${line.branchId} • مستودع ${line.warehouseId}'
                          '${line.memo.isEmpty ? "" : " • ${line.memo}"}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 10, color: Colors.black45)),
                    ],
                  ),
                ),
                SizedBox(
                  width: 72,
                  child: Text(
                    line.debitMinor > 0
                        ? MoneyInput.format(line.debitMinor)
                        : '—',
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                SizedBox(
                  width: 72,
                  child: Text(
                    line.creditMinor > 0
                        ? MoneyInput.format(line.creditMinor)
                        : '—',
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 12),
        Text(
          'توازن القيد: مدين ${MoneyInput.format(entry.totalDebitMinor)} • '
          'دائن ${MoneyInput.format(entry.totalCreditMinor)}',
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: balanced ? Colors.green.shade700 : Colors.red.shade700),
        ),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          children: [
            // زر «المستند الأصلي» — القفز من القيد إلى مستند صاحبه (7.1.0).
            OutlinedButton.icon(
              key: const ValueKey('original-doc-btn'),
              onPressed: () => openDocDetails(context, state, entry.docId),
              icon: const Icon(Icons.description_outlined, size: 16),
              label: const Text('المستند الأصلي'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ],
    ),
  );
}

/// نافذة سجل التدقيق الخاص بمستند — صفوف AuditLog المطابقة
/// (docRef = رقم المستند) مع حالة سلسلة الهاش (سليمة/مكسورة) والهاش
/// المختصر لكل صف (7.1.0).
void openDocAuditSheet(
    BuildContext context, AppState state, String docId) {
  final rows = state.tracking.auditRowsForDoc(docId);
  final chainOk = state.db.audit.verify();
  AppSheet.show<void>(
    context,
    title: 'سجل التدقيق — $docId',
    initialHeight: 0.75,
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: chainOk
                ? Colors.green.withOpacity(0.08)
                : Colors.red.withOpacity(0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: chainOk ? Colors.green : Colors.red, width: 1),
          ),
          child: Row(
            children: [
              Icon(chainOk ? Icons.verified : Icons.gpp_bad,
                  size: 18, color: chainOk ? Colors.green : Colors.red),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'سلسلة الهاش: ${chainOk ? "سليمة" : "مكسورة"} • '
                  'صفوف مطابقة: ${rows.length}',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: chainOk ? Colors.green.shade800 : Colors.red.shade800),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: rows.isEmpty
              ? const Center(
                  child: Text('لا صفوف تدقيق مطابقة لهذا المستند.',
                      style: TextStyle(fontSize: 12)))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (ctx, i) {
                    final r = rows[i];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Text('#${r.seq}',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.bold)),
                      title: Text(
                        '${DocumentTrackingService.actionTitleAr(r.action)} '
                        '— ${r.actor}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      subtitle: Text(
                        '${r.at.toLocal().toString().substring(0, 19)} • '
                        'hash ${r.rowHash.substring(0, 8)}…',
                        style:
                            const TextStyle(fontSize: 10, fontFamily: 'monospace'),
                      ),
                    );
                  },
                ),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إغلاق'),
          ),
        ),
      ],
    ),
  );
}

/// نص المستند المنسق للطباعة والمشاركة.
String _docTextFor(AppState state, _DocHeader h) {
  final buf = StringBuffer();
  buf.writeln('حـساب+ — ${h.typeAr}');
  buf.writeln('الرقم: ${h.id}');
  buf.writeln('الحالة: ${h.statusAr}');
  if (h.date != null) {
    buf.writeln('التاريخ: ${h.date!.toLocal().toString().substring(0, 19)}');
  }
  if (h.totalMinor != null) {
    buf.writeln('الإجمالي: ${MoneyInput.format(h.totalMinor!)} ${h.currency}');
  }
  if (h.subtitleAr.isNotEmpty) buf.writeln(h.subtitleAr);
  buf.writeln('— سجل الأحداث —');
  for (final e in state.tracking.eventsForDocument(h.id)) {
    buf.writeln('${e.at.toLocal().toString().substring(0, 16)} | '
        '${e.actor} | ${e.titleAr}${e.statusAr == null ? "" : " (${e.statusAr})"}');
  }
  return buf.toString();
}
