import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../chat/chat_screen.dart';
import '../chat/chat_store.dart';
import '../chat/chat_widgets.dart';
import '../models/app_role.dart';
import '../state/auth_store.dart';
import '../state/family_store.dart';
import '../state/ui_memory.dart';
import '../theme/app_theme.dart';
import '../widgets/logo.dart';
import 'admin_screen.dart';
import 'dashboard_screen.dart';
import 'documents_screen.dart';
import 'kinship_screen.dart';
import 'person_form_screen.dart';
import 'person_search.dart';
import 'tree_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

/// The five tabs, in their places: 0 الرئيسية, 1 الشجرة, 2 القرابة,
/// 3 المحادثات, 4 الإدارة. A shorter app (owner, 2026-12-23: [Me.shortApp])
/// has no الرئيسية, and the tree is its first tab.
class _HomeShellState extends State<HomeShell> {
  int _index = (UiMemory.getInt('tab') ?? 0).clamp(0, 4);

  /// This account has the shorter app (set in [build]: the administration may
  /// change it while the app is open).
  bool _short = false;

  int get _home => _short ? 1 : 0;
  final _treeBack = TreeBackController();
  final _chatBack = ChatBackController();

  /// Bumped each time the admin tab is opened, so it reloads its lists.
  int _adminVisits = 0;

  // Made once: changing the tab must not build the pages again.
  late final _dashboard = DashboardScreen(onOpenTree: () => _goTo(1));
  late final _tree = TreeScreen(controller: _treeBack, onBack: _goHome);
  late final _treeFirst = TreeScreen(controller: _treeBack);
  late final _kinship = KinshipScreen(onBack: _goHome);
  late final _chat = ChatScreen(onBack: _goHome, controller: _chatBack);
  late Widget _admin = AdminScreen(visit: _adminVisits, onBack: _goHome);

  void _goHome() => _goTo(_home);

  void _goTo(int i) {
    setState(() {
      if (i == 4 && _index != 4) {
        _admin = AdminScreen(visit: ++_adminVisits, onBack: _goHome);
      }
      _index = i;
    });
    UiMemory.setValue('tab', i);
  }

  @override
  Widget build(BuildContext context) {
    final pending = context.select<FamilyStore, int>((s) => s.pendingCount);
    final isEmpty = context.select<FamilyStore, bool>((s) => s.isEmpty);
    if (isEmpty) return const _EmptyTree();
    // What came since المحادثات was last open; each room inside keeps its own.
    final unread = context.select<ChatStore, int>((c) => c.unread.count);
    _short = context.select<AuthStore, bool>((a) => a.me?.shortApp ?? false);
    final tabs = _short ? const [1, 2, 3, 4] : const [0, 1, 2, 3, 4];
    final index = tabs.contains(_index) ? _index : _home;
    // The same tree in its place either way, so that it keeps where it was.
    final pages = [_short ? const SizedBox.shrink() : _dashboard, _short ? _treeFirst : _tree, _kinship, _chat, _admin];
    return PopScope(
      canPop: index == _home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (index == 1 && _treeBack.handle()) return;
        if (index == 3 && _chatBack.handle()) return;
        _goHome();
      },
      child: Scaffold(
        body: NasabBackdrop(
          child: IndexedStack(
            index: index,
            children: [
              for (var i = 0; i < pages.length; i++) _Tab(shown: i == index, child: pages[i]),
            ],
          ),
        ),
        // The tree's search (owner, 2026-12-23), outside its page: the page
        // opens where the user left it, often far below its header. Beside
        // it «الوثائق والمصادر» (owner, 2026-12-24), for every account.
        floatingActionButton: index == 1
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FloatingActionButton.extended(
                    key: const Key('tree-documents'),
                    heroTag: null,
                    backgroundColor: AppColors.emerald800,
                    foregroundColor: AppColors.gold400,
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const DocumentsScreen()),
                    ),
                    icon: const Icon(Icons.history_edu_rounded),
                    label: const Text('الوثائق'),
                  ),
                  const SizedBox(width: 10),
                  FloatingActionButton.extended(
                    key: const Key('tree-search'),
                    heroTag: null,
                    backgroundColor: AppColors.gold500,
                    foregroundColor: AppColors.emerald950,
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const TreeSearchScreen()),
                    ),
                    icon: const Icon(Icons.search_rounded),
                    label: const Text('بحث'),
                  ),
                ],
              )
            : null,
        bottomNavigationBar: NavigationBar(
          selectedIndex: tabs.indexOf(index),
          onDestinationSelected: (i) => _goTo(tabs[i]),
          destinations: [
            if (!_short)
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
                isLabelVisible: unread > 0,
                label: Text(chatCount(unread)),
                child: const Icon(Icons.forum_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: unread > 0,
                label: Text(chatCount(unread)),
                child: const Icon(Icons.forum_rounded),
              ),
              label: 'المحادثات',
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

/// A tab that is not shown does not follow the store: it is brought up to date
/// when it is opened. A change then costs the one page on the screen, not four.
class _Tab extends StatefulWidget {
  const _Tab({required this.shown, required this.child});
  final bool shown;
  final Widget child;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  InheritedContext<FamilyStore?>? _followers;
  bool _missed = false;

  void _changed() {
    if (widget.shown) {
      _followers?.markNeedsNotifyDependents();
    } else {
      _missed = true;
    }
  }

  VoidCallback _listen(InheritedContext<FamilyStore?> followers, FamilyStore store) {
    _followers = followers;
    store.addListener(_changed);
    return () {
      store.removeListener(_changed);
      _followers = null;
    };
  }

  @override
  void didUpdateWidget(covariant _Tab old) {
    super.didUpdateWidget(old);
    if (widget.shown && _missed) {
      _missed = false;
      _followers?.markNeedsNotifyDependents();
    }
  }

  @override
  Widget build(BuildContext context) => TickerMode(
    // A waiting circle left on a hidden page would turn, and draw, for good.
    enabled: widget.shown,
    child: InheritedProvider<FamilyStore>.value(
      value: context.read<FamilyStore>(),
      startListening: _listen,
      child: widget.child,
    ),
  );
}

/// Shown while the tree has no people yet.
class _EmptyTree extends StatelessWidget {
  const _EmptyTree();

  @override
  Widget build(BuildContext context) {
    // Only a super admin adds a first ancestor; an account that sees nothing
    // (its name was removed from the tree) is told whom to ask.
    final admin = context.select<FamilyStore, bool>((s) => s.role == AppRole.superAdmin);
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
              Text(
                admin ? 'ابدأ بإضافة الجد الأول، ثم أضف ذريته.' : 'لا أسماء تظهر لحسابك. تواصل مع إدارة التطبيق.',
                textAlign: TextAlign.center,
              ),
              if (admin) ...[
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
            ],
          ),
        ),
      ),
    );
  }
}
