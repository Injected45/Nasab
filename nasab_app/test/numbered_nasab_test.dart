import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/person_detail_screen.dart';
import 'package:provider/provider.dart';

void main() {
  Person p(
    int id,
    String name,
    int? father, {
    String? nick,
    Gender g = Gender.male,
  }) => Person(
    id: id,
    firstName: name,
    fatherId: father,
    nickname: nick,
    gender: g,
  );

  // آدم ← عبدالمطلب ← عبدالله ← محمد ﷺ ← فاطمة ← الحسن ← حسين ← برعاص(+ رضي الله عنه)
  final persons = [
    p(1, 'آدم', null, nick: 'عليه السلام'),
    p(2, 'عبدالمطلب', 1),
    p(3, 'عبدالله', 2),
    p(4, 'محمد', 3),
    p(5, 'فاطمة', 4, g: Gender.female),
    p(6, 'الحسن', 5, nick: 'رضي الله عنه'),
    p(7, 'حسين', 6),
    p(8, 'محمد', 7, nick: 'برعاص'),
  ];

  test('numbered nasab runs from Adam through the Prophet to the person', () {
    final g = Genealogy(persons, const []);
    final text = g.numberedNasab(persons.last);
    final lines = text.split('\n');
    expect(lines.first, '1- آدم عليه السلام');
    expect(lines.last, '8- محمد برعاص');
    expect(text, contains('4- محمد ﷺ'));
    expect(text, isNot(contains('رضي الله')));
    expect(lines.length, 8);
  });

  testWidgets('the person card has a button that copies the numbered nasab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    String? clip;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clip = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final store = memoryStore(
      persons: persons,
      marriages: const [],
      events: const [],
      selectedId: 8,
    );
    await store.start(preferredSelectedId: 8);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: store),
          Provider.value(value: store.repo),
        ],
        child: const MaterialApp(home: PersonDetailScreen(personId: 7)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('نسخ النسب مرقّمًا'));
    await tester.pumpAndSettle();
    expect(clip, startsWith('1- آدم عليه السلام'));
    expect(clip!.split('\n').last, '7- حسين');
    expect(find.textContaining('تم نسخ النسب مرقّمًا'), findsOneWidget);
    expect(find.byType(NasabApp), findsNothing);
  });
}
