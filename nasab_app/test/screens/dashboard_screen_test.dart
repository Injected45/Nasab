import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/models/family_event.dart';

import '../fakes/fake_family_repository.dart';
import '../helpers.dart';

void main() {
  testWidgets('members do not see the post-event button', (tester) async {
    await pumpApp(tester, role: 'member');
    expect(find.byTooltip('نشر إشعار'), findsNothing);
  });

  testWidgets('posting adds the event to the top of the feed', (tester) async {
    final repo = FakeFamilyRepository();
    await pumpApp(tester, role: 'branch_supervisor', repo: repo, size: const Size(430, 1400));

    await tester.tap(find.byTooltip('نشر إشعار'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'العنوان'), 'عقد قران');
    await tester.tap(find.text('نشر'));
    await tester.pumpAndSettle();

    expect(repo.eventList.first.title, 'عقد قران');
    expect(find.text('عقد قران'), findsOneWidget);
    expect(find.text('تم إرسال إشعار لأعضاء العائلة.'), findsOneWidget);
  });

  test('relative dates in Arabic', () {
    final now = DateTime(2026, 11, 28, 15);
    expect(FamilyEvent.relativeDate(DateTime(2026, 11, 28), now: now), 'اليوم');
    expect(FamilyEvent.relativeDate(DateTime(2026, 11, 27), now: now), 'أمس');
    expect(FamilyEvent.relativeDate(DateTime(2026, 11, 29), now: now), 'غداً');
    expect(FamilyEvent.relativeDate(DateTime(2026, 1, 5), now: now), '2026/1/5');
    expect(FamilyEvent.relativeDate(null, now: now), 'إعلان اجتماعي');
  });

  test('events parse from the API', () {
    final e = FamilyEvent.fromApi({
      'id': 3,
      'type': 'death_notice',
      'title': 'نعي',
      'details': null,
      'event_date': '2026-11-27',
      'author': {'id': 1, 'name': 'مدير'},
      'can_delete': true,
      'created_at': '2026-11-27T10:00:00Z',
    }, now: DateTime(2026, 11, 28));
    expect(e.type, EventType.deathNotice);
    expect(e.date, 'أمس');
    expect(e.authorName, 'مدير');
    expect(e.canDelete, isTrue);
  });
}
