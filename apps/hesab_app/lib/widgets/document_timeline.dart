/// التايملاين الموحد للمستندات — شريط أحداث عمودي لكل مستند (7.1.0).
///
/// يعرض لكل مستند (فاتورة بيع/شراء، أمر شراء، GRN، سلفة، مسير رواتب،
/// قيد يومية، سند صندوق) شريط أحداث عمودي: كل حدث يحمل (الوقت النسبي،
/// الفاعل الحقيقي userId، الحدث، الحالة، وملاحظة اختيارية)، والأحداث
/// تُبنى من [DocumentTrackingService] فوق (AuditLog + حالة المستند +
/// القيود + الدفعات + المخزون + المستندات المرتبطة). النقر على أي حدث
/// يفتح تفاصيله الكاملة. مقروء على 360×800 بلا أي فيض — نصوص مقيدة
/// بحدود أسطر وEllipsis في كل صف.
library;

import 'package:flutter/material.dart';
import 'package:hisab_core/hisab_core.dart';

/// الوقت النسبي المختصر — «الآن»، «منذ 5 دقائق»، «منذ 3 ساعات»،
/// «منذ يومين»، وثم التاريخ المحلي القصير.
String relativeTimeAr(DateTime at, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final d = ref.difference(at);
  if (d.inSeconds < 60) return 'الآن';
  if (d.inMinutes < 60) return 'منذ ${d.inMinutes} دقيقة';
  if (d.inHours < 24) return 'منذ ${d.inHours} ساعة';
  if (d.inDays < 30) return 'منذ ${d.inDays} يوم';
  return at.toLocal().toString().substring(0, 10);
}

/// لون الحدث حسب نوعه — تصنيف بصري ثابت على كل الشاشات.
Color eventColorFor(TrackingEventKind kind) => switch (kind) {
      TrackingEventKind.create => Colors.blue,
      TrackingEventKind.entry => Colors.indigo,
      TrackingEventKind.cash => Colors.green,
      TrackingEventKind.inventory => Colors.brown,
      TrackingEventKind.status => Colors.teal,
      TrackingEventKind.payment => Colors.green,
      TrackingEventKind.reversal => Colors.red,
      TrackingEventKind.hr => Colors.deepPurple,
      TrackingEventKind.other => Colors.grey,
    };

/// أيقونة الحدث حسب نوعه.
IconData eventIconFor(TrackingEventKind kind) => switch (kind) {
      TrackingEventKind.create => Icons.description_outlined,
      TrackingEventKind.entry => Icons.account_balance,
      TrackingEventKind.cash => Icons.payments_outlined,
      TrackingEventKind.inventory => Icons.inventory_2_outlined,
      TrackingEventKind.status => Icons.flag_outlined,
      TrackingEventKind.payment => Icons.currency_exchange,
      TrackingEventKind.reversal => Icons.undo,
      TrackingEventKind.hr => Icons.person_outline,
      TrackingEventKind.other => Icons.circle_outlined,
    };

/// شريط الأحداث العمودي الموحد — للدخول من أي شاشة تفاصيل مستند
/// أو بطاقة موظف.
class DocumentTimeline extends StatelessWidget {
  /// الأحداث المبنية من خدمة التتبع (مرتبة تصاعدياً).
  final List<TrackingEvent> events;

  /// نقرة اختيارية على حدث — تُفتح تفاصيل الحدث افتراضياً عند الإغلاق.
  final void Function(TrackingEvent)? onEventTap;

  /// عنوان البطاقة الظاهر أعلى الشريط.
  final String title;

  const DocumentTimeline({
    super.key,
    required this.events,
    this.onEventTap,
    this.title = 'سجل الأحداث',
  });

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title.isNotEmpty) ...[
            Text(title, style: _titleStyle(context)),
            const SizedBox(height: 6),
          ],
          const Text(
            'لا أحداث مسجلة بعد — أول عملية على هذا المستند تظهر هنا.',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title.isNotEmpty) ...[
          Text(title, style: _titleStyle(context)),
          const SizedBox(height: 6),
        ],
        // عمود الأحداث: نقطة + خط رابط + بطاقة الصف — بلا Row ضيق،
        // فكل صف بطاقة كاملة العرض لا تفيض على 360.
        for (var i = 0; i < events.length; i++)
          _TimelineRow(
            event: events[i],
            isFirst: i == 0,
            isLast: i == events.length - 1,
            onTap: () {
              if (onEventTap != null) {
                onEventTap!(events[i]);
              } else {
                _showEventDetails(context, events[i]);
              }
            },
          ),
      ],
    );
  }

  TextStyle _titleStyle(BuildContext context) => Theme.of(context)
      .textTheme
      .titleSmall
      ?.copyWith(fontWeight: FontWeight.bold) ??
      const TextStyle(fontSize: 14, fontWeight: FontWeight.bold);

  /// تفاصيل حدث واحد — كل الحقول مع الوقت الكامل المحلي.
  void _showEventDetails(BuildContext context, TrackingEvent e) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Row(
            children: [
              Icon(eventIconFor(e.kind),
                  size: 20, color: eventColorFor(e.kind)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  e.titleAr,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _detailRow('الوقت الكامل', e.at.toLocal().toString().substring(0, 19)),
              _detailRow('الوقت النسبي', relativeTimeAr(e.at)),
              _detailRow('الفاعل', e.actor),
              _detailRow('الحدث', e.actionKey),
              if (e.statusAr != null && e.statusAr!.isNotEmpty)
                _detailRow('الحالة', e.statusAr!),
              if (e.detailAr.isNotEmpty) _detailRow('ملاحظة', e.detailAr),
              if (e.refId != null && e.refId!.isNotEmpty)
                _detailRow('المرجع', e.refId!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _detailRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 92,
              child: Text('$label:',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold)),
            ),
            Expanded(
              child: Text(value,
                  style: const TextStyle(fontSize: 12, height: 1.4)),
            ),
          ],
        ),
      );
}

/// صف واحد في الشريط العمودي — نقطة ملونة بخط رابط وبطاقة نصية.
class _TimelineRow extends StatelessWidget {
  final TrackingEvent event;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onTap;

  const _TimelineRow({
    required this.event,
    required this.isFirst,
    required this.isLast,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = eventColorFor(event.kind);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // العمود الرأسي: نصف خط أعلى + نقطة + نصف خط أسفل.
          SizedBox(
            width: 20,
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    width: 2,
                    color: isFirst
                        ? Colors.transparent
                        : color.withOpacity(0.35),
                  ),
                ),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color.withOpacity(0.18),
                    border: Border.all(color: color, width: 2),
                  ),
                ),
                Expanded(
                  child: Container(
                    width: 2,
                    color: isLast
                        ? Colors.transparent
                        : color.withOpacity(0.35),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // بطاقة الحدث — تتسع لكامل العرض المتبقي بلا فيض أبداً.
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onTap,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.06),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: color.withOpacity(0.25)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // العنوان + شارة الحالة في سطر واحد مضموم.
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              event.titleAr,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.bold),
                            ),
                          ),
                          if (event.statusAr != null &&
                              event.statusAr!.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: color.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                event.statusAr!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 10,
                                    color: color,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      // الفاعل الحقيقي + الوقت النسبي.
                      Text(
                        '${event.actor} • ${relativeTimeAr(event.at)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11, color: Colors.grey.shade700),
                      ),
                      // الملاحظة الاختيارية.
                      if (event.detailAr.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            event.detailAr,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.black54),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// مخطط دورة P2P المرئي — [مسودة]→[معتمد]→[مستلم]→[مفوتر]→[مسدد].
///
/// كل مرحلة تُفعَّل عند إتمامها (دائرة ممتلئة بعلامة صح) وتعرض (من قام
/// بها + الوقت النسبي). المخطط أفقي قابل للتمرير داخلياً فلا يفيض على
/// 360 إطلاقاً، والفوارق الحمراء للمطابقة الثلاثية تُعرض بأسفلها
/// بالوحدات الصغرى (Int) حصراً.
class P2pCycleWidget extends StatelessWidget {
  final List<P2pStage> stages;

  /// نتيجة المطابقة الثلاثية — تُعرض بالأحمر عند الحجب فقط.
  final ThreeWayMatchResult? match;

  const P2pCycleWidget({super.key, required this.stages, this.match});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('دورة الشراء P2P',
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        // تمرير أفقي مضمون — خمس مراحل لا تضيق عن شاشة 360 أبداً.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true, // RTL: المسودة أقصى اليمين كما يطلب الاتجاه العربي.
          child: Row(
            children: [
              for (var i = 0; i < stages.length; i++) ...[
                _P2pStep(stage: stages[i], index: i),
                if (i < stages.length - 1)
                  Container(
                    width: 22,
                    height: 2,
                    margin: const EdgeInsets.only(bottom: 34),
                    color: stages[i].done
                        ? Colors.blue.shade600
                        : Colors.grey.shade300,
                  ),
              ],
            ],
          ),
        ),
        // تنبيه المطابقة الثلاثية — أحمر مع الفارق بالوحدات الصغرى (Int).
        if (match != null && match!.isBlocked) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.red.shade300),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        size: 18, color: Colors.red),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'فشلت المطابقة الثلاثية — عملية جديدة محجوبة',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                for (final issue in match!.issues)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1),
                    child: Text(
                      '• ${issue.messageAr} — الفارق: ${issue.varianceMinor}',
                      style: TextStyle(
                          fontSize: 11, color: Colors.red.shade700),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// خطوة واحدة في مخطط P2P — دائرة + تسمية + (الفاعل • الوقت).
class _P2pStep extends StatelessWidget {
  final P2pStage stage;
  final int index;

  const _P2pStep({required this.stage, required this.index});

  @override
  Widget build(BuildContext context) {
    final color =
        stage.done ? Colors.blue.shade600 : Colors.grey.shade400;
    return SizedBox(
      width: 74,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: stage.done ? color : Colors.white,
              border: Border.all(color: color, width: 2),
            ),
            child: Icon(
              stage.done ? Icons.check : Icons.circle_outlined,
              size: 16,
              color: stage.done ? Colors.white : Colors.grey.shade400,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            stage.titleAr,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: stage.done ? color : Colors.grey.shade600),
          ),
          Text(
            stage.done
                ? '${stage.actor}\n${relativeTimeAr(stage.at!)}'
                : '—',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 9, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }
}
