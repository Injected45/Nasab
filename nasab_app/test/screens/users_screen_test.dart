import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/domain/accounts.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:nasab_app/screens/users_screen.dart';
import 'package:nasab_app/theme/app_theme.dart';
import 'package:nasab_app/widgets/person_picker.dart';

import '../fakes/fake_family_repository.dart';
import '../fixtures/real_tree.dart';
import '../helpers.dart';

void main() {
  testWidgets('a subscriber is registered by his name in the tree, and sees his line up to the top by default',
      (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('تسجيل مشترك'));
    await tester.pumpAndSettle();
    expect(find.text('يرى نسبه حتى'), findsOneWidget);
    expect(find.text('بموافقتي'), findsOneWidget, reason: 'he adds through review unless told otherwise');
    await tester.tap(find.text('اسمه في الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#7'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.widgetWithText(TextField, 'الاسم')).controller!.text, startsWith('المهدي'),
        reason: 'his name comes from the tree');
    await tester.enterText(find.widgetWithText(TextField, 'رقم الواتساب'), '0915550124');
    // Up to his grandfather سالم, and he adds nothing.
    await tester.tap(find.byType(DropdownButtonFormField<int?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('سالم (أبو سالم)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('لا يضيف'));
    await tester.tap(find.text('تسجيل'));
    await tester.pumpAndSettle();

    expect(find.text('اسمه في الشجرة'), findsNothing, reason: 'sheet closed');
    final made = repo.accounts.single;
    expect((made.phone, made.role, made.linkedPersonId, made.viewScope, made.viewRootPersonId),
        ('+218915550124', AppRole.viewer, 7, 'line', 4));
    await unfoldAccount(tester, made.name);
    expect(find.textContaining('يرى نسبه حتى سالم وذريته'), findsOneWidget, reason: 'list reloaded');
    expect(find.text('0915550124'), findsOneWidget, reason: 'the number as people write it');
  });

// Owner, 2026-12-22: «يسمح له برؤية إخوته وفروعهم … أعمامه وفروعهم وهكذا».
  // المهدي (7): 7 → عبدالله 6 → سالم 4 → برعاص 3 → عدنان 2 → آدم 1.
  testWidgets('a subscriber sees wider step by step, with the names counted, never above his ceiling', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();
    Future<void> choose(Finder field, String item) async {
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item).last);
      await tester.pumpAndSettle();
    }

    final reach = find.byType(DropdownButtonFormField<int?>).first;
    final branches = find.widgetWithText(DropdownButtonFormField<int?>, 'ويرى من الفروع');
    String seen() => tester.widget<Text>(find.byKey(const ValueKey('seen-count'))).data!;

    await tester.tap(find.text('تسجيل مشترك'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('اسمه في الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#7'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'رقم الواتساب'), '0915550125');
    await choose(reach, 'برعاص (الجد الجامع للفرع)');
    expect(seen(), 'الأسماء التي يراها: 4 من 10', reason: 'his line up to برعاص and his own');

    // His father's grandfather's branch: برعاص and all under him.
    await choose(branches, 'أعمام أبيه وفروعهم');
    expect(seen(), 'الأسماء التي يراها: 8 من 10');
    await tester.tap(find.text('تسجيل'));
    await tester.pumpAndSettle();
    var made = repo.accounts.single;
    expect((made.viewRootPersonId, made.viewBranchPersonId), (3, 3));
    await unfoldAccount(tester, made.name);
    expect(find.textContaining('يرى نسبه حتى برعاص وأعمام أبيه وفروعهم'), findsOneWidget);

    // A lower ceiling takes the branches above it back to his own.
    await openAccountForm(tester, made.name);
    await choose(reach, 'سالم (أبو سالم)');
    expect(seen(), 'الأسماء التي يراها: 3 من 10');
    await choose(branches, 'إخوته وفروعهم');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    made = repo.accounts.single;
    expect((made.viewRootPersonId, made.viewBranchPersonId), (4, 6));
    expect(find.textContaining('يرى نسبه حتى سالم وإخوته وفروعهم'), findsOneWidget);
  });

  // Owner, 2026-12-24: the accounts folded to their names, in two lists, the
  // activated from the oldest activation down, each numbered in a green circle,
  // and an orange one for an account that has not entered the app yet. The
  // stopped ones in a list of their own, numbered apart in red.
  testWidgets('the activated accounts come first, the oldest activation on top, each folded to its name',
      (tester) async {
    UserAccount account(int id, String name, {DateTime? first, DateTime? last, DateTime? seen, bool active = true}) =>
        UserAccount(
      id: id,
      name: name,
      phone: '+21891555010$id',
      role: AppRole.member,
      roleLabel: 'عضو',
      scopeLabel: '',
      isActive: active,
      firstLoginAt: first,
      lastLoginAt: last ?? first,
      lastSeenAt: seen,
    );
    final repo = FakeFamilyRepository()
      ..accounts = [
        account(1, 'دال'),
        account(2, 'جيم'),
        account(3, 'ألف', first: DateTime(2026, 12, 1, 8, 0), last: DateTime(2026, 12, 20), seen: DateTime(2026, 12, 3, 9, 5)),
        // A server that does not send the first sign-in yet: its last one.
        account(4, 'هاء', last: DateTime(2026, 12, 2)),
        account(5, 'باء', first: DateTime(2026, 11, 20), last: DateTime(2026, 12, 22)),
        // Stopped: one that never entered, and one that did, before all the others.
        account(6, 'زاي', active: false),
        account(7, 'واو', first: DateTime(2026, 11, 1), active: false),
      ];
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    final order = [
      'مستخدمون مفعّلون', 'باء', 'ألف', 'هاء', //
      'مستخدمون غير مفعّلين', 'دال', 'جيم', //
      'مستخدمون موقوفون', 'واو', 'زاي',
    ];
    for (var i = 1; i < order.length; i++) {
      expect(top(order[i - 1]), lessThan(top(order[i])), reason: '${order[i - 1]} above ${order[i]}');
    }
    (String, Color?) number(int id) {
      final circle = tester.widget<CircleAvatar>(
        find.descendant(of: find.byKey(Key('user-number-$id')), matching: find.byType(CircleAvatar)),
      );
      return ((circle.child! as Text).data!, circle.backgroundColor);
    }

    const green = AppColors.emerald700, orange = AppColors.orange600, red = AppColors.danger;
    expect([for (final id in [5, 3, 4]) number(id)], [('1', green), ('2', green), ('3', green)]);
    expect([for (final id in [1, 2]) number(id)], [('1', orange), ('2', orange)]);
    expect([for (final id in [7, 6]) number(id)], [('1', red), ('2', red)]);

    // Folded: the name only.
    expect(find.text('آخر فتح للتطبيق: 2026/12/3 - 09:05'), findsNothing);
    expect(find.text('لم يدخل بعد'), findsNothing);
    expect(find.text('0915550103'), findsNothing);
    await unfoldAccount(tester, 'ألف');
    expect(find.text('آخر فتح للتطبيق: 2026/12/3 - 09:05'), findsOneWidget);
    expect(find.text('أول دخول للتطبيق: 2026/12/1 - 08:00'), findsOneWidget);
    expect(find.text('0915550103'), findsOneWidget);
    await unfoldAccount(tester, 'جيم');
    expect(find.text('لم يدخل بعد'), findsOneWidget);
    await tester.tap(find.text('ألف'));
    await tester.pumpAndSettle();
    expect(find.text('0915550103'), findsNothing, reason: 'folded again');

    // Found by a search, an account keeps its number.
    await tester.enterText(find.byKey(const Key('users-search')), 'هاء');
    await tester.pumpAndSettle();
    expect(number(4), ('3', green));
    expect(find.text('مستخدمون غير مفعّلين'), findsNothing, reason: 'none of them matches');
    expect(find.text('النتائج: 1 من 7'), findsOneWidget);
    expect(find.text('مستخدمون موقوفون'), findsNothing);
  });

  // Owner, 2026-12-24: «سطر الصلاحية … بلون أخضر داكن بحجم أكبر، بارز، ورقم
  // المستخدم يكون متاحاً للضغط عليه للاتصال المباشر».
  testWidgets('an open account shows what he may do in bold green, and its number calls him', (tester) async {
    final real = UsersScreen.dial;
    addTearDown(() => UsersScreen.dial = real);
    final called = <Uri>[];
    var answer = true;
    UsersScreen.dial = (uri) async {
      called.add(uri);
      return answer;
    };
    final repo = FakeFamilyRepository()
      ..accounts = [
        const UserAccount(
          id: 2,
          name: 'زيد',
          phone: '+218915550102',
          role: AppRole.member,
          roleLabel: 'يضيف بموافقة الإدارة',
          scopeLabel: 'يرى نسبه حتى محمد',
          isActive: true,
        ),
      ];
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();
    await unfoldAccount(tester, 'زيد');

    final reach = tester.widget<Text>(find.byKey(const Key('user-reach-2')));
    expect(reach.data, 'يضيف بموافقة الإدارة • يرى نسبه حتى محمد');
    expect((reach.style!.color, reach.style!.fontWeight, reach.style!.fontSize), (AppColors.emerald800, FontWeight.w900, 16));

    await tester.tap(find.text('0915550102'));
    await tester.pumpAndSettle();
    expect(called, [Uri.parse('tel:+218915550102')]);

    answer = false;
    await tester.tap(find.byKey(const Key('user-call-2')));
    await tester.pumpAndSettle();
    expect(find.text('تعذر فتح الاتصال على هذا الجهاز.'), findsOneWidget);
  });

  testWidgets('an account\'s additions and edits open from its row', (tester) async {
    final repo = FakeFamilyRepository()
      ..accounts = [
        const UserAccount(
          id: 2,
          name: 'عضو',
          phone: '+218915550102',
          role: AppRole.member,
          roleLabel: 'عضو',
          scopeLabel: '',
          isActive: true,
        ),
      ]
      ..activity = {
        2: const UserActivity(added: 4, edited: 2, pending: 1, truncated: true, items: [
          ActivityItem(action: 'request.add', personName: 'سالم بن علي', status: RequestStatus.pending),
          ActivityItem(action: 'person.updated', personId: 7, personName: 'محمد بن علي', fields: ['nickname']),
        ]),
      };
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();

    // A narrow phone: neither the list of accounts nor the activity may
    // overflow. The dashboard underneath is not what is checked here.
    final errors = <String>[];
    final report = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.toString());
    tester.view.physicalSize = const Size(360, 1400);
    await tester.pumpAndSettle();
    await unfoldAccount(tester, 'عضو');
    await tester.tap(find.text('الإضافات والتعديلات'));
    await tester.pumpAndSettle();
    FlutterError.onError = report;
    expect(errors.where((e) => e.contains('users_screen.dart') || e.contains('user_activity_screen.dart')), isEmpty);

    expect(find.text('الإضافات: 4 • التعديلات: 2 • بانتظار المراجعة: 1'), findsOneWidget);
    expect(find.text('تظهر أحدث 2 عملية فقط.'), findsOneWidget);
    expect(find.text('طلب إضافة — سالم بن علي'), findsOneWidget);
    expect(find.text('بانتظار المراجعة'), findsOneWidget);
    expect(find.text('تعديل — محمد بن علي'), findsOneWidget);
    expect(find.text('تغيير: الكنية'), findsOneWidget);
    expect(find.textContaining('آخر تسجيل دخول: لم يدخل بعد'), findsOneWidget);

    await tester.tap(find.text('تعديل — محمد بن علي'));
    await tester.pumpAndSettle();
    expect(find.byType(PersonDetailScreen), findsOneWidget);
  });

  testWidgets('pull to refresh picks up accounts created elsewhere', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();

    await repo.createUser({'name': 'من جهاز آخر', 'phone': '+218915550199', 'role': 'member', 'linked_person_id': 7});
    await tester.fling(find.byType(RefreshIndicator), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(find.text('من جهاز آخر'), findsOneWidget);
  });

  // Owner, 2026-12-23: «لما يفتح أي عضو جديد يكون مثبت على هذه الصلاحية …
  // يرى نسبه حتى محمد (برعاص) ويرى من الفروع ذرية أبوفراج»; a change after
  // that is made for him alone. Of أبوفراج's offspring always, else his
  // father's grandfather («أعمام أبيه وفروعهم»).
  group('a new subscriber sees, until told otherwise:', () {
    test('up to برعاص, with the offspring of أبوفراج (152) when he is of it, else of his father\'s grandfather', () {
      final t = RealTree.load();
      final g = Genealogy(t.persons, t.marriages);
      ({int ceiling, int branch})? of(int id) => AccountRules.newcomerView(g, id);
      expect(g.baras?.id, 66);
      expect(of(219), (ceiling: 66, branch: 152), reason: 'المهدي: أبوفراج is his father\'s grandfather');
      expect(of(228), (ceiling: 66, branch: 152), reason: 'ابوفراج بن الغرياني, a grandson: all of أبوفراج, not his uncles only');
      expect(of(206), (ceiling: 66, branch: 152), reason: 'the other أبوفراج is not the one meant');
      expect(of(162), (ceiling: 66, branch: 132), reason: 'عبدالرسول, of المبروك: his father\'s grandfather محمود');
      expect(of(119), (ceiling: 66, branch: 66), reason: 'a son of برعاص: never above him');
      expect(of(152), (ceiling: 66, branch: 128), reason: 'أبوفراج himself is not of his own offspring');
      expect(of(66), isNull, reason: 'برعاص and those above him: up to كعب, as before');
      expect(of(65), isNull);
    });

    testWidgets('the form opens on it, follows the name picked, and keeps a choice made by hand', (tester) async {
      tester.view.physicalSize = const Size(430, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final t = RealTree.load();
      final store = memoryStore(persons: t.persons, marriages: t.marriages);
      await tester.pumpWidget(await testApp(store));
      await tester.pumpAndSettle();
      final ctx = tester.element(find.byType(Scaffold).first);
      Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
      await tester.pumpAndSettle();
      Future<void> pick(String name, int id) async {
        await tester.tap(find.byType(PersonField));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, 'ابحث بالاسم أو اللقب...'), name);
        await tester.pumpAndSettle();
        await tester.tap(find.text('#$id'));
        await tester.pumpAndSettle();
      }

      final reach = find.byType(DropdownButtonFormField<int?>).first;
      final branches = find.widgetWithText(DropdownButtonFormField<int?>, 'ويرى من الفروع');
      (int?, int?) shown() => (
        tester.widget<DropdownButtonFormField<int?>>(reach).initialValue,
        tester.widget<DropdownButtonFormField<int?>>(branches).initialValue,
      );

      await tester.tap(find.text('تسجيل مشترك'));
      await tester.pumpAndSettle();
      await pick('عبدالرسول', 162);
      expect(shown(), (66, 132));
      // «والإضافة في ذريته بموافقتي يكون دائماً … والإدارة العليا مغلقة».
      expect(tester.widget<SegmentedButton<AppRole>>(find.byType(SegmentedButton<AppRole>)).selected, {AppRole.member});
      expect(tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'الإدارة العليا')).value, isFalse);
      await pick('المهدي', 219);
      expect(shown(), (66, 152), reason: 'another name picked instead: what he sees follows him');
      await tester.enterText(find.widgetWithText(TextField, 'رقم الواتساب'), '0915550126');
      await tester.tap(find.text('تسجيل'));
      await tester.pumpAndSettle();
      final made = fakeOf(store).accounts.single;
      expect((made.role, made.linkedPersonId, made.viewScope, made.viewRootPersonId, made.viewBranchPersonId),
          (AppRole.member, 219, 'line', 66, 152));
      await unfoldAccount(tester, made.name);
      expect(find.textContaining('يرى نسبه حتى محمد وأعمام أبيه وفروعهم'), findsOneWidget);

      // Set by hand, it stays when the name is changed (narrowed where it no
      // longer fits).
      await tester.tap(find.text('تسجيل مشترك'));
      await tester.pumpAndSettle();
      await pick('المهدي', 219);
      await tester.tap(branches);
      await tester.pumpAndSettle();
      await tester.tap(find.text('إخوته وفروعهم').last);
      await tester.pumpAndSettle();
      expect(shown(), (66, 205));
      await pick('عبدالرسول', 162);
      expect(shown(), (66, null), reason: 'his brothers\' branch is not on this line: his own');
    });
  });

  // Owner, 2026-12-23: a «حذف» button in each account but his own. The account
  // is stopped and leaves the list; the tree is not touched.
  testWidgets('an account is deleted from its form, with or without a connection, never his own', (tester) async {
    UserAccount account(int id, String name) => UserAccount(
      id: id,
      name: name,
      phone: '+21891555010$id',
      role: id == 1 ? AppRole.superAdmin : AppRole.member,
      roleLabel: '',
      scopeLabel: '',
      isActive: true,
    );
    final repo = FakeFamilyRepository()..accounts = [account(1, 'مدير'), account(2, 'زيد'), account(3, 'عمرو')];
    final store = await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final persons = store.persons.length;
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();

    Future<void> delete(String name) async {
      await openAccountForm(tester, name);
      await tester.ensureVisible(find.byKey(const Key('delete-user')));
      await tester.tap(find.byKey(const Key('delete-user')));
      await tester.pumpAndSettle();
      expect(find.textContaining('لا يفتح إلا إذا سجّلته من جديد'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete-user-confirm')));
      await tester.pumpAndSettle();
    }

    await openAccountForm(tester, 'مدير');
    expect(find.byKey(const Key('delete-user')), findsNothing, reason: 'not his own account');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await delete('زيد');
    expect(repo.accounts.map((u) => u.id), [1, 3]);
    expect(find.text('زيد'), findsNothing);

    // Without a connection it leaves the list at once, and goes when it can.
    repo.offline = true;
    await delete('عمرو');
    expect(find.text('عمرو'), findsNothing);
    expect(repo.accounts.map((u) => u.id), [1, 3]);
    repo.offline = false;
    await store.refresh();
    await tester.pumpAndSettle();
    expect(repo.accounts.map((u) => u.id), [1]);
    expect(find.text('عمرو'), findsNothing);
    expect(store.persons.length, persons, reason: 'the tree is not touched');
  });

  // Owner, 2026-12-24: «بحث ذكي … باي اسم او حرف او كلمة», or by phone.
  testWidgets('the accounts are searched by any part of the name or the phone', (tester) async {
    UserAccount account(int id, String name, String phone) => UserAccount(
      id: id,
      name: name,
      phone: phone,
      role: AppRole.member,
      roleLabel: 'عضو',
      scopeLabel: '',
      isActive: true,
    );
    final repo = FakeFamilyRepository()
      ..accounts = [
        account(1, 'أحمد علي الفراج', '+218925550101'),
        account(2, 'عبد الله المهدي', '+218915550202'),
        account(3, 'علي أحمد', '+218935550303'),
      ];
    await pumpApp(tester, repo: repo, size: const Size(430, 1400));
    final ctx = tester.element(find.byType(Scaffold).first);
    Navigator.push(ctx, MaterialPageRoute(builder: (_) => const UsersScreen()));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('users-search'));
    List<String> shown() => [
      for (final n in ['أحمد علي الفراج', 'عبد الله المهدي', 'علي أحمد'])
        if (find.text(n).evaluate().isNotEmpty) n,
    ];

    await tester.enterText(field, 'احمد');
    await tester.pumpAndSettle();
    expect(shown(), ['أحمد علي الفراج', 'علي أحمد']);
    expect(find.text('النتائج: 2 من 3'), findsOneWidget);

    await tester.enterText(field, 'عبدالله');
    await tester.pumpAndSettle();
    expect(shown(), ['عبد الله المهدي']);

    // Typed on an Arabic keyboard; the field keeps 0-9.
    await tester.enterText(field, '٠٩٣٥');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '0935');
    expect(shown(), ['علي أحمد']);

    await tester.enterText(field, 'خالد');
    await tester.pumpAndSettle();
    expect(shown(), isEmpty);
    expect(find.text('لا توجد نتائج مطابقة.'), findsOneWidget);

    await tester.tap(find.byTooltip('مسح البحث'));
    await tester.pumpAndSettle();
    expect(shown().length, 3);
    expect(find.text('مستخدمون غير مفعّلين'), findsOneWidget);
    expect(find.text('مستخدمون مفعّلون'), findsNothing, reason: 'none has entered the app yet');
  });
}
