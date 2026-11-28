import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/family_store.dart';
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
  int _index = 0;

  /// Bumped each time the admin tab is opened, so it reloads its lists.
  int _adminVisits = 0;

  void _goTo(int i) => setState(() {
        if (i == 3 && _index != 3) _adminVisits++;
        _index = i;
      });

  @override
  Widget build(BuildContext context) {
    final pending = context.select<FamilyStore, int>((s) => s.pendingCount);
    final pages = [
      DashboardScreen(onOpenTree: () => _goTo(1)),
      const TreeScreen(),
      const KinshipScreen(),
      AdminScreen(visit: _adminVisits),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      floatingActionButton: _index <= 1
          ? FloatingActionButton.extended(
              heroTag: 'add',
              onPressed: () {
                final store = context.read<FamilyStore>();
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => PersonFormScreen(fatherId: store.selectedId)),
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
          const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'الرئيسية'),
          const NavigationDestination(icon: Icon(Icons.account_tree_outlined), selectedIcon: Icon(Icons.account_tree_rounded), label: 'الشجرة'),
          const NavigationDestination(icon: Icon(Icons.explore_outlined), selectedIcon: Icon(Icons.explore_rounded), label: 'القرابة'),
          NavigationDestination(
            icon: Badge(isLabelVisible: pending > 0, label: Text('$pending'), child: const Icon(Icons.shield_outlined)),
            selectedIcon: Badge(isLabelVisible: pending > 0, label: Text('$pending'), child: const Icon(Icons.shield_rounded)),
            label: 'الإدارة',
          ),
        ],
      ),
    );
  }
}
