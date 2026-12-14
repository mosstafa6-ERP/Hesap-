/// حساب+ — واجهة 2026: الهيكل الجذري الاستجابي (RTL).
///
/// قاعدة الهاتف أولاً: على الشاشات الأضيق من 700 بكسل لا يوجد شريط جانبي
/// ثابت إطلاقاً — المحتوى يأخذ كامل العرض، والتنقل عبر Drawer منسدل يفتحه
/// زر القائمة. على الشاشات العريضة: الشريط ثابت + Expanded للمحتوى.
/// كل شاشة تعمل فوق النواة الوظيفية (hisab_core) عبر [AppState]: عمليات
/// ذرّية، RBAC من طبقة الخدمة، سجل تدقيق بسلسلة هاش، ومال int بالوحدة الصغرى.
library;

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'screens/ai_chat_screen.dart';
import 'screens/cash_registers_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/pos_screen.dart';
import 'screens/purchases_screen.dart';
import 'screens/warehouse_transfer_screen.dart';
import 'version.dart';
import 'widgets/app_sidebar.dart';

/// نقطة كسر الهاتف/السطح المكتب — تحت العتبة: Drawer؛ فوقها: شريط ثابت.
const double kNarrowBreakpoint = 700;

void main() {
  runApp(const HesabApp());
}

class HesabApp extends StatelessWidget {
  const HesabApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'حـساب+ | واجهة 2026',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const RootShell(),
    );
  }
}

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  late final AppState state;

  @override
  void initState() {
    super.initState();
    state = AppState();
    state.addListener(_refresh);
  }

  @override
  void dispose() {
    state.removeListener(_refresh);
    state.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _select(AppSection section) {
    setState(() => state.selectSection(section));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= kNarrowBreakpoint;
        if (wide) {
          // سطح المكتب: الشريط الجانبي ثابت بجوار المحتوى.
          return Scaffold(
            body: Row(
              children: [
                AppSidebar(
                  state: state,
                  onSelect: _select,
                  onShowAbout: _showAbout,
                  width: 260,
                ),
                Expanded(child: _bodyFor(state.selectedSection)),
              ],
            ),
          );
        }
        // الهاتف: بلا شريط ثابت — Drawer منسدل + شريط علوي بزر القائمة.
        final section = state.selectedSection;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              section.titleAr,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.info_outline),
                tooltip: 'حول التطبيق',
                onPressed: _showAbout,
              ),
            ],
          ),
          drawer: Drawer(
            child: SafeArea(
              child: AppSidebar(
                state: state,
                onSelect: _select,
                onShowAbout: _showAbout,
                // اختيار قسم من الـ Drawer يغلقه فوراً.
                onNavigated: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
          body: _bodyFor(section),
        );
      },
    );
  }

  /// نافذة «حول التطبيق» — رقم الإصدار وبناءه ظاهران بوضوح.
  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.account_balance_wallet, size: 40),
          title: const Text('$kAppName — حول التطبيق'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('الإصدار: $kAppVersion (بناء $kAppBuild)',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('واجهة 2026 الاستجابية — Drawer على الهاتف، '
                  'شريط ثابت على الشاشات العريضة.'),
              const SizedBox(height: 8),
              const Text('مال int بالوحدة الصغرى حصراً، RBAC وتدقيق '
                  'بسلسلة هاش، ومحرك عملات ل.س/\$.'),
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

  Widget _bodyFor(AppSection section) {
    switch (section) {
      case AppSection.dashboard:
        return DashboardScreen(
          state: state,
          onOpenPos: () => _select(AppSection.pos),
        );
      case AppSection.pos:
        return PosScreen(state: state);
      case AppSection.cashRegisters:
        return CashRegistersScreen(state: state);
      case AppSection.purchases:
        return PurchasesScreen(state: state);
      case AppSection.transfers:
        return WarehouseTransferScreen(state: state);
      case AppSection.aiAgent:
        return AiChatScreen(state: state);
    }
  }
}
