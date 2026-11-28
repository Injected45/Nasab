import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/family_store.dart';
import '../state/ui_memory.dart';
import '../widgets/logo.dart';
import 'admin_screen.dart';
import 'dashboard_screen.dart';
import 'kinship_screen.dart';
import 'person_form_screen.dart';
import 'tree_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = (UiMemory.getInt('tab') ?? 0).clamp(0, 3);
  final _treeBack = TreeBackController();

  void _goTo(int i) {
    setState(() => _index = i);
    UiMemory.setValue('tab', i);
  }

  @override
  Widget build(BuildContext context) {
    final pending = context.select<FamilyStore, int>((s) => s.pending.length);
    final isEmpty = context.select<FamilyStore, bool>((s) => s.isEmpty);
    if (isEmpty) return const _EmptyTree();
    final pages = [
      DashboardScreen(onOpenTree: () => _goTo(1)),
      TreeScreen(controller: _treeBack, onBack: () => _goTo(0)),
      KinshipScreen(onBack: () => _goTo(0)),
      AdminScreen(onBack: () => _goTo(0)),
    ];
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_index == 1 && _treeBack.handle()) return;
        _goTo(0);
      },
      child: Scaffold(
        body: NasabBackdrop(
          child: IndexedStack(index: _index, children: pages),
        ),
        floatingActionButton: _index <= 1
            ? FloatingActionButton.extended(
                heroTag: 'add',
                onPressed: () {
                  final store = context.read<FamilyStore>();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          PersonFormScreen(fatherId: store.selectedId),
                    ),
                  );
                },
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('إضافة فرد'),
              )
            : null,
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _goTo,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'الرئيسية',
            ),
            const NavigationDestination(
              icon: Icon(Icons.account_tree_outlined),
              selectedIcon: Icon(Icons.account_tree_rounded),
              label: 'الشجرة',
            ),
            const NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore_rounded),
              label: 'القرابة',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: pending > 0,
                label: Text('$pending'),
                child: const Icon(Icons.shield_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: pending > 0,
                label: Text('$pending'),
                child: const Icon(Icons.shield_rounded),
              ),
              label: 'الإدارة',
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown while the tree has no people yet.
class _EmptyTree extends StatelessWidget {
  const _EmptyTree();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const NasabLogo(size: 160),
              const SizedBox(height: 16),
              Text(
                'الشجرة فارغة',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              const Text(
                'ابدأ بإضافة الجد الأول، ثم أضف ذريته.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PersonFormScreen()),
                ),
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('إضافة الجد الأول'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
