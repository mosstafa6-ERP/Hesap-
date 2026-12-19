/// شاشة الوكيل الذكي — دردشة داخلية تنفذ الأوامر المالية المعقدة.
///
/// مثال مرجعي: «أعط الموزع زياد 150$» ⇒ يفك الأمر، يجد صندوق الدولار،
/// وإن لم يكفِ رصيده يحوّل آلياً من صندوق الليرة بالسعر المعتمد ثم يدفع
/// ويسجل كل شيء. الرفض من طبقة الخدمة (RBAC) يظهر برسالة واضحة.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';

import '../app_state.dart';

class _ChatMessage {
  final String text;
  final bool fromUser;
  final List<String> steps;

  const _ChatMessage(this.text, {required this.fromUser, this.steps = const []});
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

  void _send(String text) {
    if (text.trim().isEmpty) return;
    // توحيد الميزات 6.2.0+59: الوكيل المتقدم (T17) أولاً — أوامر مركبة
    // (سلفة موظف، كشف حساب، أعمار، تقييم موردين، اقتراحات) — وإن لم يفهم
    // الأمر يعود للوكيل الأساسي (أوامر الصناديق والتحويل والرصيد).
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
        ),
      );
      _inputCtrl.clear();
    });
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
            padding: const EdgeInsets.all(16),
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
            child: ListView.builder(
              controller: _scrollCtrl,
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
                      color: m.fromUser ? const Color(0xFF2563EB) : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.text,
                          style: TextStyle(
                            color: m.fromUser ? Colors.white : Colors.black87,
                          ),
                        ),
                        for (final step in m.steps) ...[
                          const SizedBox(height: 4),
                          Text(
                            '↳ $step',
                            style: TextStyle(
                              fontSize: 12,
                              color: m.fromUser ? Colors.white70 : Colors.black54,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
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
