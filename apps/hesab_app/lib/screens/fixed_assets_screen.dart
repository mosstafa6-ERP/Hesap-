/// شاشة الأصول الثابتة — قائمة الأصول والإهلاك (صلاحية manageAssets).
library;

import 'package:flutter/material.dart';

import '../app_state.dart';

class FixedAssetsScreen extends StatelessWidget {
  final AppState state;

  const FixedAssetsScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final assets = state.fixedAssets;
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
              '— الإهلاك الشهري يُرحَّل من شاشة governance والنواة (T16).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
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
