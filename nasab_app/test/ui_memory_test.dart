import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/state/ui_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(UiMemory.reset);

  test('is off until initialised', () {
    UiMemory.setValue('tab', 2);
    expect(UiMemory.getInt('tab'), isNull);
    expect(UiMemory.isOpen('n:1'), isFalse);
  });

  test('remembers tab, open names and selections across a restart', () async {
    SharedPreferences.setMockInitialValues({});
    var prefs = await SharedPreferences.getInstance();
    UiMemory.init(prefs);
    UiMemory.setValue('tab', 1);
    UiMemory.setValue('treeScroll', 420.5);
    UiMemory.setOpen('n:7', true);
    UiMemory.setOpen('n:9', true);
    UiMemory.setOpen('n:9', false);
    UiMemory.setSelection('bp:66', 3);
    UiMemory.setSelection('at:3', 7);

    // «restart»: forget everything in memory, load again from the saved prefs
    UiMemory.reset();
    prefs = await SharedPreferences.getInstance();
    UiMemory.init(prefs);
    expect(UiMemory.getInt('tab'), 1);
    expect(UiMemory.getDouble('treeScroll'), 420.5);
    expect(UiMemory.isOpen('n:7'), isTrue);
    expect(UiMemory.isOpen('n:9'), isFalse);
    expect(UiMemory.selection('bp:66'), 3);
    expect(UiMemory.selection('at:3'), 7);

    UiMemory.setSelection('at:3', null);
    expect(UiMemory.selection('at:3'), isNull);
  });
}
