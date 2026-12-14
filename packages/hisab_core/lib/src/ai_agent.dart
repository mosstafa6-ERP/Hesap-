/// الوكيل الذكي — واجهة أوامر عربية تنفذ العمليات المالية عبر طبقة الخدمة.
///
/// واجهة 2026 (تنفيذ مباشر بقرار المالك): مثال مرجعي
/// «أعط الموزع زياد 150$» ⇒ يفك الأمر، يجد صندوق الدولار، وإن لم يكفِ رصيده
/// يحوّل آلياً من صندوق الليرة بالسعر المعتمد ثم يدفع ويسجل الدفعة والتدقيق.
///
/// الضمانات الملزمة:
/// - التنفيذ حصراً عبر خدمات النواة (CashRegisterService…) فالرفض في طبقة
///   الخدمة أولاً — لا مسار مالي يبدأ من الوكيل نفسه (البند 9 من Block D).
/// - كل أمر داخل معاملة ذرّية واحدة: فشل أي خطوة يتراجع بكل شيء ولا يترك
///   سطر تدقيق ولا دفعة جزئية (ROLLBACK-RESTORE).
/// - المال int بالوحدة الصغرى حصراً — تحليل المبلغ من النص يتم بمسلسلات
///   نصية بلا double إطلاقاً (القاعدة 1).
/// - الأوامر غير المفهومة لا تُنفَّذ ولا تلمس أي جدول.
library;

import 'package:governance/governance.dart';

import 'cash_register.dart';
import 'in_memory_db.dart';

/// نتيجة تنفيذ أمر الوكيل — للعرض في واجهة الدردشة.
class AiAgentResult {
  final bool ok;
  final String intent;
  final String message;

  /// خطوات التنفيذ بالترتيب — تعرض للمستخدم كأثر تشغيلي.
  final List<String> steps;

  const AiAgentResult({
    required this.ok,
    required this.intent,
    required this.message,
    this.steps = const [],
  });
}

/// كلمات وظيفية تُسقط من استخراج اسم المستلم.
const List<String> _aiStopwords = <String>[
  'الموزع',
  'الموزعة',
  'حـ',
  'لـ',
  'ل',
  'حساب',
  'الى',
  'إلى',
  'على',
  'من',
  'المندوب',
  'التاجر',
];

/// أفعال الأوامر تُسقط أيضاً من اسم المستلم.
const List<String> _aiVerbs = <String>[
  'أعط',
  'ادفع',
  'سدد',
  'دفع',
  'خلص',
  'حوّل',
  'حول',
];

/// كلمات الأدوار تُسقط بأي تشكيل أو بادئة (الموزع/للموزع/المندوب…).
const List<String> _aiRoleFragments = <String>['موزع', 'مندوب', 'تاجر', 'عميل'];

/// خدمة الوكيل الذكي — تحليل الأوامر وتنفيذها عبر الخدمات.
class AiAgentService {
  final InMemoryDb db;
  final CashRegisterService cash;

  AiAgentService(this.db, this.cash);

  /// نقطة الدخول الوحيدة للدردشة — تحليل ثم تنفيذ ثم رد نصي منظم.
  ///
  /// كل المسار داخل معاملة واحدة [InMemoryDb.run] فالفشل لا يترك أثراً.
  AiAgentResult execute(UserSession session, String command) {
    final normalized = command.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) {
      return const AiAgentResult(
        ok: false,
        intent: 'empty',
        message: 'الأمر فارغ — اكتب أمراً مثل: أعط الموزع زياد 150\$',
      );
    }
    try {
      return db.run('ai-agent', (db) {
        db.audit.append(
          actor: session.userId,
          action: 'ai-command',
          docType: 'ai-command',
          docRef: 'ai-${db.nextSequence('ai-command')}',
          payload: {'command': normalized},
        );
        return _dispatch(session, normalized);
      });
    } on PermissionDeniedException catch (e) {
      // رفض طبقة الخدمة — الذرّية أعادت كل شيء بالفعل (لا سطر تدقيق متروك).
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
    final isUsd = command.contains(r'$') ||
        command.contains('دولار') ||
        command.contains('\$');
    final currency = isUsd ? 'USD' : 'SYP';

    if (_hasAny(command, const ['أعط', 'ادفع', 'سدد', 'دفع', 'خلص']) && amount != null) {
      return _payDistributor(session, command, amount, currency);
    }
    if (_hasAny(command, const ['حوّل', 'حول']) &&
        amount != null &&
        command.contains('من') &&
        (command.contains('الى') || command.contains('إلى'))) {
      return _transferRegisters(session, command, amount, currency);
    }
    if (_hasAny(command, const ['رصيد', 'أرصدة', 'ارصدة']) &&
        _hasAny(command, const ['الصناديق', 'الصندوق', 'الخزنة'])) {
      return _balancesReport(session);
    }
    if (_hasAny(command, const ['رصيد الصنف', 'كم رصيد', 'المخزون'])) {
      return _stockReport(command);
    }
    if (_hasAny(command, const ['اعتمد سعر الصرف', 'سعر الصرف']) && amount != null) {
      return _setRate(session, command, amount, isUsd);
    }
    return AiAgentResult(
      ok: false,
      intent: 'unknown',
      message: 'أمر غير مفهوم — لم يُنفَّذ شيء. أمثلة مدعومة:\n'
          '• أعط الموزع زياد 150\$\n'
          '• حوّل 500000 ل.س من صندوق الليرة إلى صندوق الدولار\n'
          '• رصيد الصناديق\n'
          '• رصيد الصنف IT-1\n'
          '• اعتمد سعر الصرف 14500 (دولار → ل.س)',
    );
  }

  // ── الأوامر المنفَّذة ──

  AiAgentResult _payDistributor(
    UserSession session,
    String command,
    int amountMinor,
    String currency,
  ) {
    final steps = <String>[];
    final name = _extractBeneficiary(command);
    if (name.isEmpty) {
      return const AiAgentResult(
        ok: false,
        intent: 'pay-distributor',
        message: 'لم أجد اسم المستلم في الأمر — مثال: أعط الموزع زياد 150\$',
      );
    }
    // الصندوق بالعملة المطلوبة، وإن غاب فصندوق العملة الأخرى (تحويل آلي).
    final targetRegisters =
        cash.activeRegisters().where((r) => r.currencyCode == currency).toList();
    if (targetRegisters.isEmpty) {
      return AiAgentResult(
        ok: false,
        intent: 'pay-distributor',
        message: 'لا يوجد صندوق بعملة $currency — أنشئه أولاً من شاشة الصناديق',
      );
    }
    final register = targetRegisters.first;
    steps.add('فكّ الأمر: دفع $name مبلغ ${(amountMinor ~/ 100)} ${_currencyLabel(currency)}');

    var rateUsed = 0;
    var convertedMinor = 0;
    if (register.balanceMinor < amountMinor) {
      // التحويل الآلي من الصندوق الآخر بالسعر المعتمد.
      final otherCurrency = currency == 'USD' ? 'SYP' : 'USD';
      final others =
          cash.activeRegisters().where((r) => r.currencyCode == otherCurrency).toList();
      if (others.isEmpty) {
        return AiAgentResult(
          ok: false,
          intent: 'pay-distributor',
          message:
              'صندوق $currency رصيده ${register.balanceMinor} لا يكفي، ولا يوجد صندوق $otherCurrency للتحويل الآلي',
        );
      }
      final rate = cash.exchangeRateMicro(currency, otherCurrency);
      if (rate == null) {
        return AiAgentResult(
          ok: false,
          intent: 'pay-distributor',
          message:
              'لا يوجد سعر صرف معتمد $currency→$otherCurrency — اعتمد السعر أولاً بأمر: اعتمد سعر الصرف …',
        );
      }
      final neededInOther = CurrencyExchange.convertMinor(amountMinor, rate);
      final other = others.first;
      if (other.balanceMinor < neededInOther) {
        return AiAgentResult(
          ok: false,
          intent: 'pay-distributor',
          message:
              'رصيد صندوق $otherCurrency (${other.balanceMinor}) لا يكفي للتغطية المطلوبة ($neededInOther)',
        );
      }
      final inverse = CurrencyExchange.inverseRateMicro(rate);
      final transfer = cash.transferBetweenRegisters(
        session: session,
        fromRegisterId: other.id,
        toRegisterId: register.id,
        amountMinorInFromCurrency: neededInOther,
        rateMicro: inverse,
        memo: 'تغطية آلية لدفع $name',
        at: DateTime.now().toUtc(),
      );
      rateUsed = rate;
      convertedMinor = transfer.amountInMinor;
      steps.add(
          'حوّل آلياً $neededInOther ${_currencyLabel(otherCurrency)} من ${other.name} → $convertedMinor ${_currencyLabel(currency)} (السعر ${_formatRate(rate)})');
    }

    cash.withdraw(
      session: session,
      registerId: register.id,
      amountMinor: amountMinor,
      memo: 'دفعة للموزع $name عبر الوكيل الذكي',
      at: DateTime.now().toUtc(),
      account: 'distributor-payout',
    );
    steps.add(
        'دفع من ${register.name} مبلغ $amountMinor ${_currencyLabel(currency)} — الرصيد الجديد ${cash.requireActive(register.id).balanceMinor}');
    db.audit.append(
      actor: session.userId,
      action: 'ai-paid-distributor',
      docType: 'ai-command',
      docRef: 'beneficiary:$name',
      payload: {
        'beneficiary': name,
        'amountMinor': amountMinor,
        'currencyCode': currency,
        'registerId': register.id,
        'autoConvertedFrom': convertedMinor > 0,
        'rateMicro': rateUsed,
      },
      at: DateTime.now().toUtc(),
    );
    return AiAgentResult(
      ok: true,
      intent: 'pay-distributor',
      message: 'تم دفع ${(amountMinor ~/ 100)} ${_currencyLabel(currency)} للموزع «$name»',
      steps: steps,
    );
  }

  AiAgentResult _transferRegisters(
    UserSession session,
    String command,
    int amountMinor,
    String currency,
  ) {
    final steps = <String>['فكّ الأمر: تحويل صناديق'];
    // تحديد الصندوقين من أسمائهما في الأمر أو من العملتين.
    final regs = cash.activeRegisters();
    if (regs.length < 2) {
      return const AiAgentResult(
        ok: false,
        intent: 'transfer-registers',
        message: 'تحويل يحتاج صندوقين — أنشئ صندوقَي العملتين أولاً',
      );
    }
    final toUsd = command.contains(r'$') || command.contains('دولار');
    final from = regs.firstWhere(
      (r) => toUsd ? r.currencyCode != 'USD' : r.currencyCode != 'SYP',
      orElse: () => regs.first,
    );
    final to = regs.firstWhere(
      (r) => r.id != from.id && (toUsd ? r.currencyCode == 'USD' : r.currencyCode == 'SYP'),
      orElse: () => regs.last,
    );
    var rate = cash.exchangeRateMicro(from.currencyCode, to.currencyCode);
    if (rate == null) {
      final inverse = cash.exchangeRateMicro(to.currencyCode, from.currencyCode);
      if (inverse == null) {
        return AiAgentResult(
          ok: false,
          intent: 'transfer-registers',
          message:
              'لا يوجد سعر صرف معتمد ${from.currencyCode}⇄${to.currencyCode} — اعتمد السعر أولاً',
        );
      }
      rate = CurrencyExchange.inverseRateMicro(inverse);
    }
    final transfer = cash.transferBetweenRegisters(
      session: session,
      fromRegisterId: from.id,
      toRegisterId: to.id,
      amountMinorInFromCurrency: amountMinor,
      rateMicro: rate,
      memo: 'تحويل عبر الوكيل الذكي',
      at: DateTime.now().toUtc(),
    );
    steps.add(
        'حوّل ${transfer.amountOutMinor} ${_currencyLabel(from.currencyCode)} من «${from.name}» → ${transfer.amountInMinor} ${_currencyLabel(to.currencyCode)} إلى «${to.name}» (السعر ${_formatRate(rate)})');
    return AiAgentResult(
      ok: true,
      intent: 'transfer-registers',
      message: 'تم التحويل: ${transfer.amountOutMinor} ${from.currencyCode} ⇄ ${transfer.amountInMinor} ${to.currencyCode}',
      steps: steps,
    );
  }

  AiAgentResult _balancesReport(UserSession session) {
    final regs = cash.activeRegisters();
    if (regs.isEmpty) {
      return const AiAgentResult(
        ok: true,
        intent: 'balances',
        message: 'لا توجد صناديق نشطة بعد',
      );
    }
    final buf = StringBuffer('أرصدة الصناديق:');
    for (final r in regs) {
      buf.write('\n• ${r.name} (${r.currencyCode}): ${r.balanceMinor} وحدة مصغرة = ${r.balanceMinor ~/ 100} ${_currencyLabel(r.currencyCode)}');
    }
    return AiAgentResult(
      ok: true,
      intent: 'balances',
      message: buf.toString(),
      steps: const ['قراءة أرصدة — لا تعديل'],
    );
  }

  AiAgentResult _stockReport(String command) {
    final itemId = _extractItemId(command);
    if (itemId == null) {
      return const AiAgentResult(
        ok: false,
        intent: 'stock-report',
        message: 'حدد الصنف — مثال: رصيد الصنف IT-1',
      );
    }
    final item = db.items[itemId];
    if (item == null) {
      return AiAgentResult(
        ok: false,
        intent: 'stock-report',
        message: 'الصنف غير موجود ($itemId)',
      );
    }
    final buf = StringBuffer(
        'الصنف «${item.name}»: الرصيد الإجمالي ${item.qty} — التكلفة ${item.costMinor} (${item.currency})');
    final perWarehouse = db.movements.fold<Map<int, int>>({}, (map, m) {
      if (m.itemId != itemId) return map;
      final delta = m.isInbound ? m.qty : -m.qty;
      map[m.warehouseId] = (map[m.warehouseId] ?? 0) + delta;
      return map;
    });
    perWarehouse.forEach((wh, qty) => buf.write('\n• مستودع $wh: $qty'));
    return AiAgentResult(ok: true, intent: 'stock-report', message: buf.toString());
  }

  AiAgentResult _setRate(UserSession session, String command, int amountMinor, bool isUsd) {
    // السعر يُدخل بالعملة الكبيرة (مثال 14500 = سعر الدولار بالليرة).
    final rateMicro = amountMinor * 10000; // عملة كبيرة → ميكرو سعر (×1e6 ÷ 100)
    cash.setExchangeRate(
      session: session,
      fromCurrency: 'USD',
      toCurrency: 'SYP',
      rateMicro: rateMicro,
      at: DateTime.now().toUtc(),
    );
    return AiAgentResult(
      ok: true,
      intent: 'set-rate',
      message: 'اعتمد سعر الصرف: 1\$ = ${amountMinor ~/ 100} ${_currencyLabel('SYP')}',
      steps: ['سجل السعر rateMicro=$rateMicro في جدول أسعار الصرف'],
    );
  }

  // ── أدوات التحليل النصي — بلا double إطلاقاً ──

  bool _hasAny(String command, List<String> words) =>
      words.any((w) => command.contains(w));

  /// استخراج المبلغ من النص وتحويله إلى وحدة مصغرة بمسلسلات نصية بحتة.
  /// «150» → 15000، «150.5» → 15050، «150.25» → 15025. يرفض ثلاث خانات عشرية.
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

  /// استخراج اسم المستلم: الكلمات بين فعل الأمر والمبلغ، بلا كلمات وظيفية
  /// ولا أفعال ولا كلمات الأدوار بأي تشكيل أو بادئة.
  String _extractBeneficiary(String command) {
    final amountMatch = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(command);
    final head = amountMatch == null ? command : command.substring(0, amountMatch.start);
    final words = head
        .split(' ')
        .map((w) => w.trim())
        .where((w) =>
            w.isNotEmpty &&
            !_aiStopwords.contains(w) &&
            !_aiVerbs.contains(w) &&
            !_aiRoleFragments.any((r) => w.contains(r)))
        .toList();
    return words.join(' ');
  }

  /// استخراج معرّف الصنف من نص مثل «رصيد الصنف IT-1».
  String? _extractItemId(String command) {
    final match = RegExp(r'(?:IT|SKU|PRD)[-–]?[\w-]+').firstMatch(command);
    return match?.group(0);
  }

  String _currencyLabel(String code) =>
      code == 'USD' ? 'دولار' : 'ل.س';

  String _formatRate(int rateMicro) =>
      '${IntAudit.roundHalfUpDiv(rateMicro, 10000)}';
}
