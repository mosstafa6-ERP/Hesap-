/// شاشة الأصول الثابتة — تسجيل الأصول والإهلاك الشهري ومراكز التكلفة
/// وسندات المصروفات (T16) بصلاحية manageAssets.
///
/// توحيد الميزات 6.2.0+59: كل عمليات T16 ملموسة من هذه الشاشة حصراً —
/// لم تعد القائمة للقراءة فقط، فالأصل يُسجَّل بقيد متوازن، والإهلاك
/// الشهري يُرحَّل بقيد متوازن، وسند المصروف يمر بمركز التكلفة الإلزامي.
library;

import 'package:flutter/material.dart';

import '../app_state.dart';

class FixedAssetsScreen extends StatefulWidget {
  final AppState state;

  const FixedAssetsScreen({super.key, required this.state});

  @override
  State<FixedAssetsScreen> createState() => _FixedAssetsScreenState();
}

class _FixedAssetsScreenState extends State<FixedAssetsScreen> {
  String _feedback = '';

  void _showFeedback(String message, {bool ok = true}) {
    setState(() => _feedback = message);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.red.shade700),
      );
    }
  }

  void _run(String opName, String Function() body) {
    final result = widget.state.runOp(opName, body);
    _showFeedback(result.message, ok: result.ok);
  }

  // ── تسجيل أصل ثابت بقيد متوازن ──

  void _openAddAssetDialog() {
    final nameCtrl = TextEditingController();
    final categoryCtrl = TextEditingController();
    final costCtrl = TextEditingController();
    final lifeCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تسجيل أصل ثابت'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم الأصل (مثل: ثلاجة عرض)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: categoryCtrl,
                decoration: const InputDecoration(
                  labelText: 'الفئة (لاتينية مثل equipment)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: costCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'الكلفة (ل.س) — تُسحب من صندوق الليرة',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: lifeCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'العمر الإنتاجي (بالأشهر)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              onPressed: () {
                _run('asset-create', () {
                  final cost = MoneyInput.parseToMinor(costCtrl.text);
                  final life = int.tryParse(lifeCtrl.text.trim());
                  if (cost == null || cost <= 0) {
                    throw ArgumentError('الكلفة رقم موجب');
                  }
                  if (life == null || life <= 0) {
                    throw ArgumentError('العمر بالأشهر رقم موجب');
                  }
                  final asset = widget.state.assetsService.createAsset(
                    session: widget.state.session,
                    name: nameCtrl.text.trim(),
                    category: categoryCtrl.text.trim().isEmpty
                        ? 'عام'
                        : categoryCtrl.text.trim(),
                    costMinor: cost,
                    usefulLifeMonths: life,
                    registerId: 'R-SYP',
                    at: DateTime.now().toUtc(),
                  );
                  return 'سُجّل الأصل ${asset.id} «${asset.name}» بقيد '
                      'متوازن — القسط الشهري يُرحَّل من زر الإهلاك';
                });
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.save),
              label: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  // ── ترحيل الإهلاك الشهري ──

  void _openDepreciationDialog() {
    final assets = widget.state.fixedAssets;
    final assetCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إهلاك شهري تلقائي'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(assets.isEmpty
                  ? 'لا أصول بعد — سجّل أصلاً أولاً.'
                  : 'الأصول: ${assets.map((a) => a.id).join("، ")}',
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              TextField(
                controller: assetCtrl,
                decoration: const InputDecoration(
                  labelText: 'معرّف الأصل (مثل FA-000001)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              const Text('يُرحَّل قيد الشهر الحالي مرة واحدة لكل أصل — '
                  'التكرار مرفوض من النواة.',
                  style: TextStyle(fontSize: 11)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              onPressed: () {
                _run('asset-depreciate', () {
                  final id = assetCtrl.text.trim();
                  if (id.isEmpty) throw ArgumentError('معرّف الأصل إلزامي');
                  final now = DateTime.now().toUtc();
                  final rec = widget.state.assetsService
                      .postMonthlyDepreciation(
                    session: widget.state.session,
                    assetId: id,
                    periodMonth: now,
                    at: now,
                  );
                  return 'رُحّل إهلاك الشهر للأصل $id بمبلغ '
                      '${MoneyInput.format(rec.amountMinor)} ل.س';
                });
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.save),
              label: const Text('ترحيل'),
            ),
          ],
        ),
      ),
    );
  }

  // ── مركز تكلفة ──

  void _openCostCenterDialog() {
    final nameCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('مركز تكلفة جديد'),
          content: TextField(
            controller: nameCtrl,
            decoration: const InputDecoration(
              labelText: 'اسم المركز (مثل: فرع حي السوق)',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              onPressed: () {
                _run('cost-center-create', () {
                  final cc = widget.state.expensesService.createCostCenter(
                    session: widget.state.session,
                    name: nameCtrl.text.trim(),
                    at: DateTime.now().toUtc(),
                  );
                  return 'أُنشئ مركز التكلفة ${cc.id} «${cc.name}»';
                });
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.save),
              label: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  // ── سند مصروف بمركز تكلفة إلزامي ──

  void _openExpenseDialog() {
    final categoryCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final ccCtrl = TextEditingController();
    final memoCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('سند مصروف بمركز تكلفة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: categoryCtrl,
                decoration: const InputDecoration(
                  labelText: 'الفئة (لاتينية مثل rent)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'المبلغ (ل.س)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ccCtrl,
                decoration: const InputDecoration(
                  labelText: 'معرّف مركز التكلفة (مثل CC-0001)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: memoCtrl,
                decoration: const InputDecoration(
                  labelText: 'البيان',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              onPressed: () {
                _run('expense-voucher', () {
                  final amount = MoneyInput.parseToMinor(amountCtrl.text);
                  if (amount == null || amount <= 0) {
                    throw ArgumentError('المبلغ رقم موجب');
                  }
                  final v = widget.state.expensesService.createExpenseVoucher(
                    session: widget.state.session,
                    category: categoryCtrl.text.trim(),
                    amountMinor: amount,
                    registerId: 'R-SYP',
                    costCenterId: ccCtrl.text.trim(),
                    memo: memoCtrl.text.trim(),
                    at: DateTime.now().toUtc(),
                  );
                  return 'سُجّل سند المصروف ${v.id} بمبلغ '
                      '${MoneyInput.format(v.amountMinor)} ل.س';
                });
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.save),
              label: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assets = widget.state.fixedAssets;
    var totalCost = 0;
    for (final a in assets) {
      totalCost += a.costMinor;
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الأصول الثابتة',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              'إجمالي كلفة الأصول المسجلة: ${MoneyInput.format(totalCost)} ل.س '
              '— الإهلاك الشهري بقيد متوازن ومصدَّر القيود الحية.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  onPressed: _openAddAssetDialog,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('تسجيل أصل'),
                ),
                OutlinedButton.icon(
                  onPressed: _openDepreciationDialog,
                  icon: const Icon(Icons.trending_down, size: 18),
                  label: const Text('إهلاك شهري'),
                ),
                OutlinedButton.icon(
                  onPressed: _openCostCenterDialog,
                  icon: const Icon(Icons.category, size: 18),
                  label: const Text('مركز تكلفة'),
                ),
                OutlinedButton.icon(
                  onPressed: _openExpenseDialog,
                  icon: const Icon(Icons.receipt, size: 18),
                  label: const Text('سند مصروف'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_feedback.isNotEmpty) Text(_feedback, style: const TextStyle(fontSize: 12)),
            if (assets.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Icon(Icons.home_work_outlined, size: 40),
                      const SizedBox(height: 8),
                      const Text('لا أصول ثابتة مسجلة بعد',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                        'سجّل أثاث المحل ومعدات التبريد والموازين وسيارات '
                        'التوصيل لتحسب إهلاكها الشهري تلقائياً.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else
              ...assets.map(
                (a) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.home_work_outlined),
                    title: Text('${a.name} (${a.id})'),
                    subtitle: Text(
                      '${a.category} • الكلفة: ${MoneyInput.format(a.costMinor)} '
                      '${a.currency} • العمر: ${a.usefulLifeMonths} شهر',
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
