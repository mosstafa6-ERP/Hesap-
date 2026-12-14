/// الوكيل المالي الذكي المتقدم — بطاقة T17 (أوامر مركبة + اقتراحات ذكية).
///
/// البند الإلزامي 9: توسيع الوكيل بأوامر عربية مركبة تعمل عبر طبقة الخدمة
/// حصراً — سلفة موظف بالاسم من الصندوق، كشف حساب عميل، أعمار الذمم،
/// تقييم الموردين — مع محرك اقتراحات ذكية يقرأ مؤشرات الحالة (أرصدة
/// منخفضة، هوامش سالبة، ذمم متأخرة، سلف قائمة، أصول مكتملة الإهلاك).
/// - التنفيذ حصراً عبر خدمات النواة (HrService / CustomerSupplierService /
///   CashRegisterService) — الرفض في طبقة الخدمة أولاً (البند 9 من Block D).
/// - كل أمر داخل معاملة ذرّية واحدة: فشل أي خطوة يتراجع بكل شيء
///   (ROLLBACK-RESTORE) — والاقتراحات قراءة حصراً بلا أي كتابة.
/// - المال int بالوحدة الصغرى حصراً — تحليل المبالغ نصي بحت بلا double
///   (القاعدة 1)، والأوامر غير المفهومة لا تُنفَّذ ولا تلمس أي جدول.
/// - ملاحظة شفافية: التحليل محلي حصراً في هذه البطاقة — أي نموذج خارجي
///   اختياري مؤجل لبطاقة لاحقة بقرار المالك (لا مفاتيح ولا شبكة هنا).
library;

import 'package:governance/governance.dart';

import 'ai_agent.dart' show AiAgentResult;
import 'cash_register.dart';
import 'customer.dart';
import 'customer_supplier_advanced.dart';
import 'hr.dart';
import 'in_memory_db.dart';

/// كلمات تُسقط عند استخراج اسم الموظف أو العميل من الأمر.
const List<String> _advStopwords = <String>[
  'سلفة',
  'سلف',
  'للموظف',
  'موظف',
  'الموظف',
  'من',
  'الصندوق',
  'صندوق',
  'كشف',
  'حساب',
  'العميل',
  'عميل',
  'للعميل',
  'الذمة',
  'ذمة',
  'ال',
  'لل',
];

/// خدمة الوكيل الذكي المتقدم — أوامر مركبة + اقتراحات ذكية.
class AiAgentAdvancedService {
  final InMemoryDb db;
  final CashRegisterService cash;

  AiAgentAdvancedService(this.db, this.cash);

  HrService get _hr => HrService(db, cash);
  CustomerSupplierService get _csp => CustomerSupplierService(db);

  /// نقطة الدخول الوحيدة للأوامر — تحليل ثم تنفيذ داخل معاملة واحدة.
  AiAgentResult execute(UserSession session, String command) {
    final normalized = command.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) {
      return const AiAgentResult(
        ok: false,
        intent: 'empty',
        message: 'الأمر فارغ — اكتب أمراً مثل: سلفة للموظف أحمد 500000',
      );
    }
    try {
      return db.run('ai-agent-advanced', (db) {
        db.audit.append(
          actor: session.userId,
          action: 'ai-command-advanced',
          docType: 'ai-command',
          docRef: 'ai2-${db.nextSequence('ai-command-advanced')}',
          payload: {'command': normalized},
        );
        return _dispatch(session, normalized);
      });
    } on PermissionDeniedException catch (e) {
      return AiAgentResult(
        ok: false,
        intent: 'denied',
        message: 'رفض الصلاحيات: ${e.toString()}',
      );
    } on InsufficientCashException catch (e) {
      return AiAgentResult(
        ok: false,
        intent: 'insufficient-cash',
        message: e.toString(),
      );
    } on StateError catch (e) {
      return AiAgentResult(
        ok: false,
        intent: 'rejected',
        message: e.message,
      );
    } on ArgumentError catch (e) {
      return AiAgentResult(
        ok: false,
        intent: 'rejected',
        message: e.message?.toString() ?? 'وسائط غير صالحة',
      );
    }
  }

  AiAgentResult _dispatch(UserSession session, String command) {
    final amount = _extractAmountMinor(command);
    final isUsd = command.contains('دولار');
    final currency = isUsd ? 'USD' : 'SYP';

    // سلفة موظف — أمر مركب عبر HrService.
    if (_hasAny(command, const ['سلفة', 'سلف']) && amount != null) {
      return _giveEmployeeAdvance(session, command, amount, currency);
    }
    // كشف حساب عميل — قراءة.
    if (_hasAny(command, const ['كشف حساب', 'كشف ذمة'])) {
      return _customerStatementReport(command);
    }
    // أعمار الذمم — قراءة.
    if (_hasAny(command, const ['أعمار', 'اعمار', 'المتأخرة', 'متأخرات'])) {
      return _agingReport(session);
    }
    // تقييم الموردين — قراءة بصلاحية.
    if (_hasAny(command, const ['تقييم الموردين', 'الموردين', 'الموردون'])) {
      return _supplierEvaluationsReport(session);
    }
    // الاقتراحات الذكية — قراءة.
    if (_hasAny(command, const ['اقتراح', 'اقتراحات', 'نصحني', 'أنذار', 'انذار'])) {
      return _suggestionsReport();
    }
    return AiAgentResult(
      ok: false,
      intent: 'unknown',
      message: 'أمر غير مفهوم — لم يُنفَّذ شيء. أمثلة مدعومة:\n'
          '• سلفة للموظف أحمد 500000\n'
          '• كشف حساب العميل زبون التجربة\n'
          '• أعمار الذمم\n'
          '• تقييم الموردين\n'
          '• اقتراحات',
    );
  }

  // ── الأوامر المنفَّذة ──

  /// سلفة موظف بالاسم أو المعرّف من صندوق عملة المبلغ — عبر HrService.
  AiAgentResult _giveEmployeeAdvance(
    UserSession session,
    String command,
    int amountMinor,
    String currency,
  ) {
    final employee = _findEmployee(command);
    if (employee == null) {
      return AiAgentResult(
        ok: false,
        intent: 'employee-advance',
        message: 'لم أجد موظفاً مطابقاً في الأمر — مثال: سلفة للموظف أحمد 500000',
      );
    }
    final registers = cash
        .activeRegisters()
        .where((r) => r.currencyCode == currency)
        .toList();
    if (registers.isEmpty) {
      return AiAgentResult(
        ok: false,
        intent: 'employee-advance',
        message: 'لا يوجد صندوق بعملة $currency — أنشئه أولاً',
      );
    }
    final register = registers.first;
    final steps = <String>[
      'فكّ الأمر: سلفة للموظف ${employee.name} (${employee.id}) مبلغ $amountMinor',
    ];
    final advance = _hr.giveAdvance(
      session: session,
      employeeId: employee.id,
      registerId: register.id,
      amountMinor: amountMinor,
      memo: 'سلفة عبر الوكيل الذكي',
      at: DateTime.now().toUtc(),
    );
    steps.add(
        'سحب من ${register.name} بقيد مدين ${employee.advanceAccount} — الرصيد الجديد ${cash.requireActive(register.id).balanceMinor}');
    db.audit.append(
      actor: session.userId,
      action: 'ai-employee-advance',
      docType: 'ai-command',
      docRef: advance.id,
      payload: {
        'employeeId': employee.id,
        'amountMinor': amountMinor,
        'currencyCode': currency,
        'registerId': register.id,
      },
      at: DateTime.now().toUtc(),
    );
    return AiAgentResult(
      ok: true,
      intent: 'employee-advance',
      message:
          'تمت السلفة للموظف «${employee.name}» مبلغ $amountMinor من ${register.name} — دينه الآن ${_hr.advanceOutstanding(employee.id)}',
      steps: steps,
    );
  }

  /// كشف حساب عميل بالاسم أو المعرّف — قراءة من القيود.
  AiAgentResult _customerStatementReport(String command) {
    final customer = _findCustomer(command);
    if (customer == null) {
      return const AiAgentResult(
        ok: false,
        intent: 'customer-statement',
        message: 'لم أجد عميلاً مطابقاً — مثال: كشف حساب العميل زبون التجربة',
      );
    }
    final statement = _csp.customerStatement(customer.id);
    final buf = StringBuffer(
        'كشف حساب «${customer.name}» (${customer.id}) — الافتتاحي ${statement.openingMinor} والإغلاق ${statement.closingMinor}:');
    for (final row in statement.rows) {
      buf.write('\n• ${row.docType} ${row.debitMinor > 0 ? 'مدين' : 'دائن'} '
          '${row.debitMinor + row.creditMinor} → الرصيد ${row.runningMinor}');
    }
    if (statement.rows.isEmpty) {
      buf.write('\n• لا حركات على الذمة');
    }
    return AiAgentResult(
      ok: true,
      intent: 'customer-statement',
      message: buf.toString(),
      steps: const ['قراءة كشف من القيود — لا تعديل'],
    );
  }

  /// أعمار الذمم المدينة — قراءة بدلالات زمنية.
  AiAgentResult _agingReport(UserSession session) {
    final report = _csp.agingReport(asOf: DateTime.now().toUtc());
    if (report.rows.isEmpty) {
      return const AiAgentResult(
        ok: true,
        intent: 'aging-report',
        message: 'لا ذمم مدينة قائمة — كل العملاء مسددون',
      );
    }
    final buf =
        StringBuffer('أعمار الذمم — الإجمالي ${report.totalOutstandingMinor}:');
    for (final row in report.rows) {
      buf.write('\n• ${row.customerName}: ${row.totalOutstandingMinor}'
          ' (31–60: ${row.bucketsMinor[AgingBucket.d30]}،'
          ' 61–90: ${row.bucketsMinor[AgingBucket.d60]}،'
          ' فوق 90: ${row.bucketsMinor[AgingBucket.d90plus]})');
    }
    return AiAgentResult(
      ok: true,
      intent: 'aging-report',
      message: buf.toString(),
      steps: const ['قراءة أعمار — لا تعديل'],
    );
  }

  /// تقييم الموردين — قراءة بصلاحية manageSuppliers.
  AiAgentResult _supplierEvaluationsReport(UserSession session) {
    final rows = _csp.supplierEvaluations(session: session);
    if (rows.isEmpty) {
      return const AiAgentResult(
        ok: true,
        intent: 'supplier-evaluations',
        message: 'لا موردين بعد — دورة مشتريات واحدة تكفي لتقييم أول',
      );
    }
    final buf = StringBuffer('تقييم الموردين:');
    for (final row in rows) {
      buf.write('\n• ${row.supplierId}: فواتير ${row.invoiceCount}'
          ' بإجمالي ${row.invoicedTotalMinor}، مسدد ${row.paidTotalMinor}،'
          ' مستحق ${row.outstandingMinor}');
    }
    return AiAgentResult(
      ok: true,
      intent: 'supplier-evaluations',
      message: buf.toString(),
      steps: const ['قراءة تقييم — لا تعديل'],
    );
  }

  // ── الاقتراحات الذكية (قراءة حصراً — لا كتابة ولا تدقيق) ──

  /// محرك الاقتراحات: يقرأ مؤشرات الحالة ويرجع نصائح قابلة للتنفيذ.
  /// الأوامر المقترحة جاهزة للنسخ إلى شريط الدردشة مباشرة.
  List<String> suggestions() {
    final out = <String>[];

    // 1) صندوق فارغ تماماً — أعلى أولوية تشغيلية.
    final regs = cash.activeRegisters();
    for (final r in regs) {
      if (r.balanceMinor == 0) {
        out.add('الصندوق «${r.name}» فارغ تماماً — أودع منه أو حوّل إليه: '
            'حوّل مبلغاً من صندوق آخر إلى ${r.id}');
      }
    }
    // 2) رصيد منخفض مقارنة بأكبر صندوق (أقل من 20%).
    if (regs.length >= 2) {
      final sorted = regs.toList()
        ..sort((a, b) => b.balanceMinor.compareTo(a.balanceMinor));
      final highest = sorted.first;
      for (final r in sorted.skip(1)) {
        if (highest.balanceMinor > 0 &&
            r.balanceMinor * 5 < highest.balanceMinor) {
          out.add('رصيد «${r.name}» (${r.balanceMinor}) منخفض مقابل '
              '«${highest.name}» (${highest.balanceMinor}) — وازن بين الصناديق');
        }
      }
    }
    // 3) منتجات سالبة الهامش — قرار المالك بالمراجعة.
    for (final p in db.products.values) {
      if (!p.isDeleted && p.isNegativeMargin) {
        out.add('المنتج «${p.name}» (${p.id}) سالب الهامش: السعر '
            '${p.fixedSalePriceMinor} < التكلفة ${p.variableCostMinor} — '
            'راجع السعر أو التكلفة');
      }
    }
    // 4) ذمم متأخرة فوق 60 يوماً — تحصيل عاجل.
    try {
      final report = _csp.agingReport(asOf: DateTime.now().toUtc());
      for (final row in report.rows) {
        final late = (row.bucketsMinor[AgingBucket.d60] ?? 0) +
            (row.bucketsMinor[AgingBucket.d90plus] ?? 0);
        if (late > 0) {
          out.add('ذمة «${row.customerName}» متأخرة فوق 60 يوماً بمبلغ $late '
              '— جهّز التحصيل أو جدّد الاتفاق');
        }
      }
    } on StateError {
      // انفصام أعمار — يُعرض كتنبيه سلامة بيانات حصراً.
      out.add('تنبيه سلامة: انفصام بين الذمم والفواتير — راجع كشوف الحسابات');
    }
    // 5) سلف موظفين قائمة — خصمها من المسيوب القادم.
    for (final e in db.employees.values) {
      if (e.isDeleted) continue;
      final debt = _hr.advanceOutstanding(e.id);
      if (debt > 0) {
        out.add('الموظف «${e.name}» (${e.id}) عليه سلفة $debt — '
            'خصمها تلقائياً من مسيوب الشهر القادم');
      }
    }
    // 6) أصول اكتمل إهلاكها — قرار استبدال.
    for (final a in db.fixedAssets.values) {
      if (a.isDeleted) continue;
      if (_accumulatedOf(a.id) >= a.depreciableBaseMinor) {
        out.add('الأصل «${a.name}» (${a.id}) اكتمل إهلاكه — قرر الإحلال أو الإبقاء');
      }
    }
    if (out.isEmpty) {
      out.add('لا تنبيهات — كل المؤشرات سليمة حالياً');
    }
    return List.unmodifiable(out);
  }

  AiAgentResult _suggestionsReport() {
    final list = suggestions();
    return AiAgentResult(
      ok: true,
      intent: 'suggestions',
      message: 'اقتراحات ذكية (${list.length}):\n' +
          list.map((s) => '• $s').join('\n'),
      steps: const ['قراءة مؤشرات — لا تعديل'],
    );
  }

  // ── أدوات التحليل النصي — بلا double إطلاقاً ──

  bool _hasAny(String command, List<String> words) =>
      words.any((w) => command.contains(w));

  /// استخراج المبلغ من النص وتحويله إلى وحدة مصغرة بمسلسلات نصية بحتة.
  int? _extractAmountMinor(String command) {
    final match = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(command);
    if (match == null) return null;
    final raw = match.group(0)!.replaceAll(',', '.');
    final dot = raw.indexOf('.');
    if (dot == -1) {
      return int.parse(raw) * 100;
    }
    final whole = raw.substring(0, dot);
    final frac = raw.substring(dot + 1);
    if (frac.length > 2) {
      throw ArgumentError('أقصى دقة منزلتان عشريتان («$raw») — القاعدة 1');
    }
    final fracPadded = frac.padRight(2, '0');
    final wholePart = whole.isEmpty ? 0 : int.parse(whole);
    return wholePart * 100 + (fracPadded.isEmpty ? 0 : int.parse(fracPadded));
  }

  /// إيجاد الموظف: بمعرّف EMP حصراً أولاً ثم بمطابقة الاسم المستخرج.
  EmployeeState? _findEmployee(String command) {
    final idMatch = RegExp(r'EMP-\d+').firstMatch(command);
    if (idMatch != null) {
      final e = db.employees[idMatch.group(0)];
      return (e != null && !e.isDeleted) ? e : null;
    }
    final name = _extractName(command);
    if (name.isEmpty) return null;
    for (final e in db.employees.values) {
      if (!e.isDeleted && e.name.contains(name)) return e;
    }
    return null;
  }

  /// إيجاد العميل: بمعرّف CUST حصراً أولاً ثم بمطابقة الاسم المستخرج.
  Customer? _findCustomer(String command) {
    final idMatch = RegExp(r'CUST-\d+').firstMatch(command);
    if (idMatch != null) {
      final c = db.customers[idMatch.group(0)];
      return (c != null && !c.isDeleted) ? c : null;
    }
    final name = _extractName(command);
    if (name.isEmpty) return null;
    for (final c in db.customers.values) {
      if (!c.isDeleted && c.name.contains(name)) return c;
    }
    return null;
  }

  /// استخراج الاسم: الكلمات قبل المبلغ بلا كلمات وظيفية.
  String _extractName(String command) {
    final amountMatch = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(command);
    final head =
        amountMatch == null ? command : command.substring(0, amountMatch.start);
    final words = head
        .split(' ')
        .map((w) => w.trim())
        .where((w) =>
            w.isNotEmpty &&
            !_advStopwords.contains(w) &&
            w != 'الموظف' &&
            w != 'للعميل')
        .toList();
    return words.join(' ').trim();
  }

  /// الإهلاك المجمع للأصل — من القيود حصراً (د10).
  int _accumulatedOf(String assetId) {
    final tb = TrialBalance.of(db.journalEntries);
    final net = tb.balanceOf('accumulated-depreciation-$assetId');
    return net <= 0 ? -net : net;
  }
}
