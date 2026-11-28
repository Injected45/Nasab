import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';

import '../fakes/fake_family_repository.dart';
import '../helpers.dart';

Future<void> openCard(WidgetTester tester, int id) async {
  final ctx = tester.element(find.byType(Scaffold).first);
  openPerson(ctx, id);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('masked phone shows the privacy notice, not the number', (tester) async {
    final repo = FakeFamilyRepository()..maskedOnCard = const ['phone', 'current_place'];
    await pumpApp(tester, role: 'member', repo: repo);
    await openCard(tester, 6);

    expect(find.text('+218-91-0000001'), findsNothing);
    expect(find.text('محجوب حسب الصلاحية'), findsNWidgets(2));
  });

  testWidgets('supervisors see the phone the server returned', (tester) async {
    await pumpApp(tester, role: 'branch_supervisor');
    await openCard(tester, 6);
    await tester.scrollUntilVisible(find.text('+218-91-0000001'), 200);
    expect(find.text('+218-91-0000001'), findsOneWidget);
  });

  testWidgets('no edit button and the reason when the server refuses', (tester) async {
    final repo = FakeFamilyRepository()
      ..can = const PersonCan(update: false, direct: false, addChild: false, reason: 'الأصل التاريخي مقفل للإدارة العليا فقط.');
    await pumpApp(tester, role: 'member', repo: repo);
    await openCard(tester, 4);

    expect(find.text('تعديل'), findsNothing);
    expect(find.text('اقتراح تعديل'), findsNothing);
    await tester.scrollUntilVisible(find.text('الأصل التاريخي مقفل للإدارة العليا فقط.'), 300);
    expect(find.text('الأصل التاريخي مقفل للإدارة العليا فقط.'), findsOneWidget);
  });

  testWidgets('members get "suggest edit" when the server queues their edits', (tester) async {
    final repo = FakeFamilyRepository()..can = const PersonCan(update: true, direct: false, addChild: true);
    await pumpApp(tester, role: 'member', repo: repo);
    await openCard(tester, 9);
    expect(find.text('اقتراح تعديل'), findsOneWidget);
  });

  testWidgets('a record merged away shows the gone message', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, repo: repo);
    repo.persons.remove(10);
    await openCard(tester, 10);
    expect(find.text('هذا السجل لم يعد موجوداً (ربما تم دمجه).'), findsOneWidget);
  });

  testWidgets('daughters read «بنت» in the nasab line and «رحمها الله»', (tester) async {
    final repo = FakeFamilyRepository();
    repo.persons[20] = const Person(id: 20, firstName: 'فاطمة', gender: Gender.female, isAlive: false, fatherId: 7);
    await pumpApp(tester, repo: repo);
    await openCard(tester, 20);
    expect(find.textContaining('فاطمة بنت المهدي'), findsOneWidget);
    expect(find.text('رحمها الله'), findsOneWidget);
  });

  // Final review #3: a card already open when its person is merged away.
  testWidgets('an open card turns into the gone message after a merge', (tester) async {
    final repo = FakeFamilyRepository();
    final store = await pumpApp(tester, repo: repo);
    await openCard(tester, 10);
    expect(find.text('اقتراح تعديل'), findsNothing);
    expect(find.text('تعديل'), findsOneWidget);

    repo.serverDelete(10);
    await store.refresh();
    await tester.pumpAndSettle();
    expect(find.text('هذا السجل لم يعد موجوداً (ربما تم دمجه).'), findsOneWidget);
    expect(find.text('تعديل'), findsNothing);
  });
}
