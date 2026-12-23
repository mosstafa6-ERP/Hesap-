/// شاشة الوكيل الذكي — دردشة داخلية تنفذ الأوامر المالية المعقدة.
///
/// مثال مرجعي: «أعط الموزع زياد 150$» ⇒ يفك الأمر، يجد صندوق الدولار،
/// وإن لم يكفِ رصيده يحوّل آلياً من صندوق الليرة بالسعر المعتمد ثم يدفع
/// ويسجل كل شيء. الرفض من طبقة الخدمة (RBAC) يظهر برسالة واضحة.
///
/// واجهة 2026: أي عملية مالية (أعط/ادفع/سدد/سلفة/حوّل) تمر أولاً على
/// نافذة تأكيد تعرض الأمر والعملية المقترحة والمبلغ قبل التنفيذ،
/// والأوامر الاستعلامية تعرض النتيجة داخل فقاعة مع زر «عرض التفاصيل»
/// يفتح تقريرها في نافذة قابلة للتمرير.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';

import '../app_state.dart';
import '../widgets/app_ui.dart';
import '../widgets/skeleton.dart';

class _ChatMessage {
  final String text;
  final bool fromUser;
  final List<String> steps;

  /// أمر استعلامي — فقاعته تحمل زر «عرض التفاصيل».
  final bool isQuery;

  const _ChatMessage(
    this.text, {
    required this.fromUser,
    this.steps = const [],
    this.isQuery = false,
  });
}

/// تصنيف الأمر قبل التنفيذ — عرضية حصراً: يحدد هل يحتاج نافذة تأكيد
/// قبل لمس النواة، ويستخرج المبلغ للعرض فقط (التنفيذ يبقى من الخدمة).
class _CommandClassification {
  final bool financial;
  final String verbAr;
  final String? amountText;

  const _CommandClassification({
    required this.financial,
    required this.verbAr,
    this.amountText,
  });

  static _CommandClassification of(String text) {
    final t = text.trim();
    const financialVerbs = {
      'أعط': 'صرف من صندوق وتسجيل سند',
      'ادفع': 'صرف من صندوق وتسجيل سند',
      'سدد': 'صرف من صندوق وتسجيل سند',
      'سلفة': 'سلفة موظف من صندوق',
      'حوّل': 'تحويل بين الصناديق بالسعر المعتمد',
      'حول': 'تحويل بين الصناديق بالسعر المعتمد',
      'اعتمد': 'سداد مستحقات',
    };
    for (final entry in financialVerbs.entries) {
      if (t.contains(entry.key)) {
        // استخراج المبلغ للعرض — أول رقم متسلسل في النص.
        final match = RegExp(r'\d[\d,\.]*').firstMatch(t);
        return _CommandClassification(
          financial: true,
          verbAr: entry.value,
          amountText: match?.group(0),
        );
      }
    }
    return const _CommandClassification(
        financial: false, verbAr: 'استعلام');
  }
}

class AiChatScreen extends StatefulWidget {
  final AppState state;

  const AiChatScreen({super.key, required this.state});

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final List<_ChatMessage> _messages = [
    const _ChatMessage(
      'أنا الوكيل الذكي لحساب+ — اكتب أمراً مالياً بالعربية. أمثلة:\n'
      '• أعط الموزع زياد 150\$\n'
      '• حوّل 725000 ل.س من صندوق الليرة إلى صندوق الدولار\n'
      '• سلفة للموظف أحمد 500000\n'
      '• كشف حساب العميل زبون التجربة\n'
      '• أعمار الذمم\n'
      '• تقييم الموردين\n'
      '• اقتراحات\n'
      '• رصيد الصناديق\n'
      '• رصيد الصنف IT-1',
      fromUser: false,
    ),
  ];

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  /// تنفيذ الأمر فعلياً — نفس المسار القوي عبر النواة (الوكيل المتقدم
  /// أولاً ثم الأساسي) بلا أي مسار مختصر.
  void _execute(String text) {
    final advanced =
        widget.state.agentAdvanced.execute(widget.state.session, text);
    final result = advanced.intent == 'unknown'
        ? widget.state.agent.execute(widget.state.session, text)
        : advanced;
    setState(() {
      _messages.add(_ChatMessage(text, fromUser: true));
      _messages.add(
        _ChatMessage(
          result.message,
          fromUser: false,
          steps: result.steps,
          isQuery: !result.ok || _CommandClassification.of(text).financial == false,
        ),
      );
      _inputCtrl.clear();
    });
    _scrollToBottom();
  }

  /// إرسال أمر من المستخدم — المالي يفتح نافذة التأكيد أولاً.
  void _send(String text) {
    if (text.trim().isEmpty) return;
    final classification = _CommandClassification.of(text);
    if (classification.financial) {
      _showConfirmationSheet(text, classification);
    } else {
      _execute(text);
    }
  }

  /// نافذة التأكيد قبل أي عملية مالية — الأمر والعملية المقترحة
  /// والمبلغ والصندوق/الحساب الذي يحدده الوكيل من النواة، بزري
  /// «تأكيد» و«إلغاء» بلا أي تنفيذ قبل الضغط.
  void _showConfirmationSheet(
      String command, _CommandClassification classification) {
    AppSheet.show<void>(
      context,
      title: 'تأكيد العملية المالية',
      initialHeight: 0.55,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('الأمر: $command',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text('العملية المقترحة: ${classification.verbAr}',
                      style: const TextStyle(fontSize: 13)),
                  if (classification.amountText != null)
                    Text('المبلغ: ${classification.amountText}',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                  const Text(
                    'الصندوق/الحساب: يحدده الوكيل من النواة ويعرضه في '
                    'خطوات التنفيذ قبل القيد النهائي.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                key: const ValueKey('agent-cancel'),
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const ValueKey('agent-confirm'),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _execute(command);
                },
                icon: const Icon(Icons.check_circle, size: 18),
                label: const Text('تأكيد'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// نافذة تفاصيل نتيجة استعلامية — النص الكامل وخطوات التنفيذ.
  void _openResultDetails(_ChatMessage m) {
    AppSheet.show<void>(
      context,
      title: 'تفاصيل النتيجة',
      initialHeight: 0.8,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(
              m.text,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
          if (m.steps.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('خطوات التنفيذ:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            for (final step in m.steps)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text('↳ $step',
                    style: const TextStyle(fontSize: 12)),
              ),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ),
        ],
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(Icons.auto_awesome, color: Color(0xFF2563EB)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'الوكيل الذكي — أوامر مالية بالعربية',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Chip(label: Text('الدور: ${widget.state.session.role.ar}')),
              ],
            ),
          ),
          Expanded(
            // Pull-to-refresh الموحد + هياكل عظمية أثناء التحديث الحي.
            child: RefreshIndicator(
              onRefresh: () => widget.state.refresh(),
              child: SkeletonOverlay(
                refreshing: widget.state.refreshing,
                child: ListView.builder(
                  controller: _scrollCtrl,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: _messages.length,
                  itemBuilder: (context, i) {
                    final m = _messages[i];
                    return Align(
                      alignment: m.fromUser
                          ? AlignmentDirectional.centerEnd
                          : AlignmentDirectional.centerStart,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.all(12),
                        constraints: const BoxConstraints(maxWidth: 560),
                        decoration: BoxDecoration(
                          // ألوان الثيم حصراً — فقاعة الوكيل تعمل في
                          // الوضع الفاتح والليلي بالتباين الصحيح بلا
                          // أي لون ثابت مكسور.
                          color: m.fromUser
                              ? const Color(0xFF2563EB)
                              : Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.text,
                          style: TextStyle(
                            color: m.fromUser
                                ? Colors.white
                                : Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        for (final step in m.steps) ...[
                          const SizedBox(height: 4),
                          Text(
                            '↳ $step',
                            style: TextStyle(
                              fontSize: 12,
                              color: m.fromUser
                                  ? Colors.white70
                                  : Colors.black54,
                            ),
                          ),
                        ],
                        // زر «عرض التفاصيل» على الفقاعات الاستعلامية —
                        // يفتح التقرير الكامل في نافذة قابلة للتمرير.
                        if (!m.fromUser && m.isQuery) ...[
                          const SizedBox(height: 6),
                          TextButton.icon(
                            key: ValueKey('agent-details-$i'),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8),
                              minimumSize: const Size(0, 32),
                            ),
                            onPressed: () => _openResultDetails(m),
                            icon: const Icon(Icons.open_in_new, size: 14),
                            label: const Text('عرض التفاصيل',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
            ),
          ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    onSubmitted: _send,
                    decoration: InputDecoration(
                      hintText: 'اكتب أمراً… مثل: أعط الموزع زياد 150\$',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.send),
                        tooltip: 'إرسال السؤال للوكيل',
                        onPressed: () => _send(_inputCtrl.text),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final s in const [
                  'أعط الموزع زياد 150\$',
                  'سلفة للموظف أحمد 500000',
                  'أعمار الذمم',
                  'تقييم الموردين',
                  'اقتراحات',
                  'رصيد الصناديق',
                  'حوّل 725000 ل.س من صندوق الليرة إلى صندوق الدولار',
                  'رصيد الصنف IT-1',
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: OutlinedButton(
                      onPressed: () => _send(s),
                      child: Text(s),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
