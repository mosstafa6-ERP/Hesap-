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
import 'boot.dart';
import 'diagnostics.dart';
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

/// اختبار الإقلاع البدائي 6.0.5+53 — نقطة الدخول البدائية لحزمة التطبيق.
///
/// نفس نقطة الإقلاع البدائية للجذر حرفياً: main() متزامن بسيط جداً لا يعتمد
/// على أي شيء، يرسم شاشة حمراء بنص «BOOT TEST 6.0.5 — OK». إن ظهرت على
/// الهاتف فالمحرك ونقطة الدخول سليمان؛ وإن لم تظهر فالمشكلة قبل Dart
/// (الـ Manifest/المحرك/مسار البناء). الإقلاع الحقيقي [bootHesabApp] يُستعاد
/// من boot.dart بعد نجاح هذا العزل مباشرة.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Directionality(
    textDirection: TextDirection.rtl,
    child: MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.red,
        body: Center(
          child: Text(
            'BOOT TEST 6.0.5 — OK',
            style: TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    ),
  ));
}

class HesabApp extends StatelessWidget {
  /// حالة التطبيق المحقونة — للاختبارات؛ null يعني إنشاء حالة حقيقية.
  final AppState? appState;

  const HesabApp({super.key, this.appState});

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
      // بوابة الخطأ القاتل: أي استثناء غير ملتقط يعرض شاشة حمراء بنص
      // الاستثناء وStackTrace بدل أي شاشة بيضاء/رمادية في أي وضع بناء.
      builder: (context, child) => FatalErrorGate(child: child!),
      home: RootShell(appState: appState),
    );
  }
}

class RootShell extends StatefulWidget {
  /// حالة محقونة من الخارج (الاختبارات) — أو حالة جديدة حقيقية.
  final AppState? appState;

  const RootShell({super.key, this.appState});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  late final AppState state;

  @override
  void initState() {
    super.initState();
    // ضمانة إضافية: التقاط الأخطاء مفعّل من أي مسار إقلاع (الجذر أو اختبار).
    // installErrorCapture عملية واحدة بلا تكديس، ولا تلمس ErrorWidget.builder
    // (إطار الاختبار يمنع تغييره داخل الاختبارات — والاستبدال الكامل يجري
    // حصراً في نقاط الإقلاع الحقيقية installDiagnostics خارج نطاقات الاختبار).
    installErrorCapture();
    state = widget.appState ?? AppState();
    state.addListener(_refresh);
    // لا استدعاء initialize هنا إطلاقاً (6.0.5+53): التهيئة الوحيدة تجري في
    // [bootHesabApp] الذي ينتظرها بالكامل قبل تركيب هذا الهيكل — استدعاؤها
    // هنا مرة ثانية كان تكراراً مزدوجاً لنفس المسار. الهيكل يعرض فقط
    // الحالات الثلاث الصريحة: تحميل / خطأ مع إعادة المحاولة / اللوحة.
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
    // الحالات الصريحة للإقلاع — تسبق رسم الهيكل كلياً.
    if (state.bootError != null) {
      return _BootErrorScreen(
        error: state.bootError!,
        onRetry: () => state.retryBoot(),
      );
    }
    if (!state.ready) {
      return const _BootLoadingScreen();
    }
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
                Expanded(
                  child: Column(
                    children: [
                      DiagnosticBar(state: state),
                      Expanded(child: _bodyFor(state.selectedSection)),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        // الهاتف: بلا شريط ثابت — Drawer منسدل + شريط علوي بزر القائمة.
        // الـ Drawer طبقة عابرة فوق الجسم ولا يدفع المحتوى خارج الشاشة.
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
          // شريط التشخيص مثبت أعلى الجسم دائماً — لا شاشة يطبع فيها
          // استثناء فراغاً صامتاً، وعدادات البيانات ظاهرة على الجهاز نفسه.
          body: Column(
            children: [
              DiagnosticBar(state: state),
              Expanded(child: _bodyFor(section)),
            ],
          ),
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
                  'بسلسلة هاش، ومحرك عملات ليرة سورية ودولار.'),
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

/// حالة التحميل الصريحة — مؤشر دوّار + نص عربي، لا شاشة فارغة أبداً.
class _BootLoadingScreen extends StatelessWidget {
  const _BootLoadingScreen();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('جارٍ تهيئة النظام وتهيئة البيانات الأولية…'),
            ],
          ),
        ),
      ),
    );
  }
}

/// حالة الخطأ الصريحة — رسالة عربية مفهومة + زر إعادة المحاولة.
class _BootErrorScreen extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const _BootErrorScreen({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.error_outline, size: 56, color: Colors.red),
                const SizedBox(height: 16),
                const Text(
                  'تعذّر تهيئة النظام',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'حدث خطأ أثناء تجهيز البيانات الأولية: $error',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('إعادة المحاولة'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
