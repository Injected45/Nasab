import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/core/token_store.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/models/suggestion.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/screens/tree_screen.dart';
import 'package:nasab_app/screens/users_screen.dart';
import 'package:nasab_app/state/auth_store.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/state/family_view.dart';
import 'package:nasab_app/state/outbox.dart';
import 'package:nasab_app/widgets/person_picker.dart';
import 'package:nasab_app/widgets/page_header.dart';

import 'fakes/fake_auth_api.dart';
import 'fakes/fake_family_repository.dart';
import 'helpers.dart';

// Owner, 2026-12-23: a new subscriber's app has no «الرئيسية», and in «الإدارة»
// no «صلاحياتي», «الخصوصية» or «التصدير والنسخ الاحتياطي»; a switch per
// account. «مقترحاتي»: a title of 30 letters at most and a suggestion of 400,
// to «مقترحات الأعضاء», where the administration reads, follows up and answers.
void main() {
  Future<(FamilyStore, AuthStore, FakeAuthApi)> open(
    WidgetTester tester, {
    String role = 'member',
    bool simple = true,
    FakeFamilyRepository? repo,
  }) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = FamilyStore(repo: (repo ?? FakeFamilyRepository())..role = role, cache: MemorySnapshotCache());
    final tokens = MemoryTokenStore();
    await tokens.write('t');
    final api = FakeAuthApi()..meOverride = {...meFor(role), 'linked_person_id': 7, 'simple_ui': simple};
    final auth = AuthStore(api, tokens);
    await auth.bootstrap();
    TreeScreen.defaultAnchor = 'baras';
    await tester.pumpWidget(NasabApp(auth: auth, store: store));
    await tester.pumpAndSettle();
    return (store, auth, api);
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(tab(label));
    await tester.pumpAndSettle();
  }

  group('the shorter app of a new subscriber:', () {
    testWidgets('no الرئيسية and the tree first; in الإدارة the notices and مقترحاتي, not the three cards', (
      tester,
    ) async {
      await open(tester);
      expect(tab('الرئيسية'), findsNothing);
      expect(find.text('شجرة النسب'), findsOneWidget, reason: 'the tree is the first tab');

      await openTab(tester, 'الإدارة');
      for (final gone in ['صلاحياتك', 'الخصوصية', 'التصدير والنسخ الاحتياطي']) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      expect(find.text('المناسبات الاجتماعية والإشعارات'), findsOneWidget, reason: 'moved here from the home page');
      expect(find.text('مقترحاتي'), findsOneWidget);

      // Back from a tab goes to the tree, not to a page he does not have.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('شجرة النسب'), findsOneWidget);
    });

    testWidgets('an account there before keeps the whole app', (tester) async {
      await open(tester, simple: false);
      expect(tab('الرئيسية'), findsOneWidget);
      await openTab(tester, 'الإدارة');
      for (final shown in ['صلاحياتك', 'الخصوصية', 'التصدير والنسخ الاحتياطي', 'مقترحاتي']) {
        expect(find.text(shown), findsOneWidget, reason: shown);
      }
    });

    testWidgets('the administration changes it, and the open app follows with no new sign-in', (tester) async {
      final (_, auth, api) = await open(tester);
      await openTab(tester, 'الإدارة');
      api.meOverride = {...api.meOverride!, 'simple_ui': false};
      await auth.recheck();
      await tester.pumpAndSettle();
      expect(tab('الرئيسية'), findsOneWidget);
      expect(find.text('صلاحياتك'), findsOneWidget, reason: 'the same tab, now whole');

      api.meOverride = {...api.meOverride!, 'simple_ui': true};
      await auth.recheck();
      await tester.pumpAndSettle();
      expect(tab('الرئيسية'), findsNothing);
      expect(find.text('صلاحياتك'), findsNothing);
    });

    testWidgets('a new subscriber is registered with it on, and it is set for each account', (tester) async {
      final repo = FakeFamilyRepository();
      await pumpApp(tester, repo: repo, size: const Size(430, 1600));
      final ctx = tester.element(find.byType(Scaffold).first);
      Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
      await tester.pumpAndSettle();
      SwitchListTile simple() => tester.widget<SwitchListTile>(find.byKey(const Key('simple-ui')));

      await tester.tap(find.text('تسجيل مشترك'));
      await tester.pumpAndSettle();
      expect(simple().value, isTrue);
      await tester.tap(find.byType(PersonField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('#7'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'رقم الواتساب'), '0915550127');
      await tester.tap(find.text('تسجيل'));
      await tester.pumpAndSettle();
      expect(repo.accounts.single.simpleUi, isTrue);

      await openAccountForm(tester, repo.accounts.single.name);
      expect(simple().value, isTrue);
      await tester.tap(find.byKey(const Key('simple-ui')));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(repo.accounts.single.simpleUi, isFalse);
    });

    // Owner, 2026-12-23: with no home page, the search moved to the tree.
    testWidgets('the tree has the search: a name found opens his card and becomes the selected', (tester) async {
      final (store, _, _) = await open(tester);
      final search = find.byKey(const Key('tree-search'));
      expect(search, findsOneWidget);

      await tester.tap(search);
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('tree-search-field'));
      await tester.enterText(field, 'لا أحد بهذا');
      await tester.pumpAndSettle();
      expect(find.text('لا توجد نتائج مطابقة.'), findsOneWidget);

      await tester.enterText(field, 'شيخ الفرع');
      await tester.pumpAndSettle();
      await tester.tap(find.text('#5'));
      await tester.pumpAndSettle();
      expect(store.selectedId, 5);
      expect(find.byType(PersonDetailScreen), findsOneWidget, reason: 'his card');

      // Back: the same results, for another of the same name, then the tree.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('#5'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('المحدد: ${store.genealogy.nameOf(store.genealogy.byId(5)!)}'), findsOneWidget);

      // Only on the tree.
      await openTab(tester, 'القرابة');
      expect(search, findsNothing);
    });

    testWidgets('the whole app has it on the tree too, beside the home page\'s', (tester) async {
      await open(tester, simple: false);
      expect(find.byKey(const Key('tree-search')), findsNothing, reason: 'the home page has its own');
      await openTab(tester, 'الشجرة');
      expect(find.byKey(const Key('tree-search')), findsOneWidget);
    });

    // Owner, 2026-12-26: the floating buttons covered the names under them.
    testWidgets('«بحث» and «الوثائق» are in the header, over nothing; «الشجرة» again goes back up to them', (tester) async {
      await open(tester);
      final search = find.byKey(const Key('tree-search')), documents = find.byKey(const Key('tree-documents'));
      expect(find.byType(FloatingActionButton), findsNothing);
      for (final b in [search, documents]) {
        expect(find.ancestor(of: b, matching: find.byType(PageHeader)), findsOneWidget);
      }
      // A short screen, so that the small test tree is longer than it.
      tester.view.physicalSize = const Size(430, 600);
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(search);
      await tester.drag(find.ancestor(of: search, matching: find.byType(ListView)).first, const Offset(0, -250));
      await tester.pumpAndSettle();
      expect(search.evaluate().isEmpty || tester.getTopLeft(search).dy < top.dy, isTrue, reason: 'it moves with the page');
      await tester.tap(find.text('الشجرة').last);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(search), top);
    });
  });

  // Once sent, a suggestion's id may also be a person's (both count from 1):
  // it stays in the list all the same.
  test('a sent suggestion is shown even when a person has its number', () {
    final view = FamilyView(persons: {1: Person(id: 1, firstName: 'آدم')}, marriages: const {}, author: 'المهدي', authorId: 1);
    view.apply(
      PendingOp(
        key: 'k',
        kind: OpKind.sendSuggestion,
        id: 1,
        fields: const {'title': 'عنوان', 'body': 'نص'},
        createdAt: DateTime(2026, 12, 23),
      ),
      rows: false,
    );
    expect(view.suggestions.single.title, 'عنوان');
  });

  group('مقترحاتي and مقترحات الأعضاء:', () {
    Future<void> compose(WidgetTester tester) async {
      await openTab(tester, 'الإدارة');
      await tester.tap(find.text('مقترحاتي'));
      await tester.pumpAndSettle();
      // It opens on the title and the suggestion under it.
      expect(find.byKey(const Key('suggestion-title')), findsOneWidget);
      expect(find.byKey(const Key('suggestion-body')), findsOneWidget);
    }

    String text(WidgetTester tester, String key) => tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

    testWidgets('a title of 30 letters at most and a suggestion of 400 reach the administration', (tester) async {
      final (store, _, _) = await open(tester);
      final fake = fakeOf(store);
      await compose(tester);

      await tester.tap(find.text('إرسال'));
      await tester.pumpAndSettle();
      expect(find.text('اكتب عنوان المقترح.'), findsOneWidget);
      expect(find.text('اكتب المقترح.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('suggestion-title')), 'ب' * 30);
      await tester.enterText(find.byKey(const Key('suggestion-title')), 'ب' * 31);
      expect(text(tester, 'suggestion-title').length, 30, reason: 'no letter past 30');
      await tester.enterText(find.byKey(const Key('suggestion-body')), 'م' * 401);
      expect(text(tester, 'suggestion-body'), isEmpty, reason: 'no letter past 400');
      await tester.enterText(find.byKey(const Key('suggestion-title')), 'تحسين البحث');
      await tester.enterText(find.byKey(const Key('suggestion-body')), 'أن يبحث بالكنية أيضاً.');
      await tester.pump();
      expect(find.text('11/30'), findsOneWidget, reason: 'the letters he has left are counted');
      await tester.tap(find.text('إرسال'));
      await tester.pumpAndSettle();

      expect(text(tester, 'suggestion-title'), isEmpty, reason: 'ready for the next one');
      final sent = fake.suggestions.single;
      expect((sent.title, sent.body, sent.authorId), ('تحسين البحث', 'أن يبحث بالكنية أيضاً.', 1));
      expect(find.text('تحسين البحث'), findsOneWidget);
      expect(find.text('أُرسل'), findsOneWidget);
    });

    testWidgets('without a connection it waits on the device and goes by itself', (tester) async {
      final (store, _, _) = await open(tester);
      final fake = fakeOf(store)..offline = true;
      await compose(tester);
      await tester.enterText(find.byKey(const Key('suggestion-title')), 'مقترح');
      await tester.enterText(find.byKey(const Key('suggestion-body')), 'نصه');
      await tester.tap(find.text('إرسال'));
      await tester.pumpAndSettle();
      expect(find.text('محفوظ على الجهاز'), findsOneWidget);
      expect(fake.suggestions, isEmpty);

      fake.offline = false;
      await store.refresh();
      await tester.pumpAndSettle();
      expect(fake.suggestions.single.title, 'مقترح');
      expect(find.text('أُرسل'), findsOneWidget);
    });

    testWidgets('the administration reads it on opening, answers it and follows it up', (tester) async {
      final repo = FakeFamilyRepository()
        ..suggestions = [
          Suggestion(
            id: 1,
            title: 'تحسين البحث',
            body: 'أن يبحث بالكنية.',
            authorId: 5,
            authorName: 'المهدي عبدالله',
            createdAt: DateTime.now(),
          ),
        ];
      final store = await pumpApp(tester, repo: repo, size: const Size(430, 2400));
      await openTab(tester, 'الإدارة');
      expect(store.newSuggestions, 1);
      await tester.tap(find.text('مقترحات الأعضاء'));
      await tester.pumpAndSettle();
      expect(find.text('جديد'), findsOneWidget);
      expect(find.textContaining('المهدي عبدالله'), findsOneWidget, reason: 'by whom');

      await tester.tap(find.text('تحسين البحث'));
      await tester.pumpAndSettle();
      expect(repo.suggestions.single.status, SuggestionStatus.read, reason: 'opened: read');
      expect(store.newSuggestions, 0);

      await tester.enterText(find.byKey(const Key('suggestion-reply')), 'شكراً، سيُضاف قريباً.');
      await tester.pump();
      await tester.tap(find.text('حفظ الرد'));
      await tester.pumpAndSettle();
      expect(repo.suggestions.single.reply, 'شكراً، سيُضاف قريباً.');

      await tester.tap(find.text('تمت المتابعة'));
      await tester.pumpAndSettle();
      expect(repo.suggestions.single.status, SuggestionStatus.done);
      expect(find.text('تمت متابعة المقترح'), findsOneWidget);
    });

    testWidgets('the subscriber sees where it stands and the answer', (tester) async {
      final repo = FakeFamilyRepository()
        ..suggestions = [
          const Suggestion(
            id: 1,
            title: 'تحسين البحث',
            body: 'أن يبحث بالكنية.',
            status: SuggestionStatus.done,
            reply: 'شكراً، سيُضاف قريباً.',
            authorId: 1,
          ),
          const Suggestion(id: 2, title: 'لغيره', body: 'نص', authorId: 9),
        ];
      await open(tester, repo: repo);
      await openTab(tester, 'الإدارة');
      await tester.tap(find.text('مقترحاتي'));
      await tester.pumpAndSettle();
      expect(find.text('تمت متابعته'), findsOneWidget);
      expect(find.text('رد الإدارة'), findsOneWidget);
      expect(find.text('شكراً، سيُضاف قريباً.'), findsOneWidget);
      expect(find.text('لغيره'), findsNothing, reason: 'his own only');
    });
  });
}
