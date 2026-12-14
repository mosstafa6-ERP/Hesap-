/// حساب+ — واجهة 2026: الهيكل الجذري (القائمة الجانبية الديناميكية + الأقسام).
///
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
import 'widgets/app_sidebar.dart';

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          AppSidebar(
            state: state,
            onSelect: (section) => setState(() => state.selectSection(section)),
          ),
          Expanded(
            child: _bodyFor(state.selectedSection),
          ),
        ],
      ),
    );
  }

  Widget _bodyFor(AppSection section) {
    switch (section) {
      case AppSection.dashboard:
        return DashboardScreen(
          state: state,
          onOpenPos: () => setState(() => state.selectSection(AppSection.pos)),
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
