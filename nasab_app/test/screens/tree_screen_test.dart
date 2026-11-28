import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/models/person.dart';

import '../fakes/fake_family_repository.dart';
import '../helpers.dart';

void main() {
  // Found on the emulator: the real tree is ~80 generations deep and the
  // full-tree view indented every level until rows had no width left.
  testWidgets('the full tree renders a 90-generation chain without overflow', (tester) async {
    final chain = [
      for (var i = 1; i <= 90; i++) Person(id: i, firstName: 'جد $i', isAlive: false, fatherId: i == 1 ? null : i - 1),
    ];
    final repo = FakeFamilyRepository(persons: chain, marriages: const []);
    final store = await pumpApp(tester, repo: repo);
    store.select(90);
    await tester.pumpAndSettle();

    await tester.tap(find.text('الشجرة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الفروع'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('الشجرة الكاملة للفروع'), findsOneWidget);
    expect(find.text('جد 1'), findsOneWidget);
  });
}
