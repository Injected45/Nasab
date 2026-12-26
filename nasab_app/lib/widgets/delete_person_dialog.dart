import 'package:flutter/material.dart';

import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import 'digits.dart';
import 'text_editing.dart';

/// Asks before deleting [p] with its whole branch, naming how many of his or
/// her descendants go with it. Shared by the person page and the family editor
/// so both say the same thing. True when confirmed.
Future<bool> confirmDeletePerson(BuildContext context, FamilyStore store, Person p) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _DeletePersonDialog(name: store.genealogy.nameOf(p), count: store.branchIds(p.id).length),
  );
  return ok == true;
}

/// A name with people under it is deleted only after their number is typed: one
/// tap too many once took the Prophet ﷺ, برعاص and every branch with it.
class _DeletePersonDialog extends StatefulWidget {
  const _DeletePersonDialog({required this.name, required this.count});
  final String name;

  /// Every name that goes: his own and his descendants'.
  final int count;

  @override
  State<_DeletePersonDialog> createState() => _DeletePersonDialogState();
}

class _DeletePersonDialogState extends State<_DeletePersonDialog> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  /// The number in either kind of digits (٣٢٨ or 328).
  static int? _number(String text) => int.tryParse(
    text.trim().replaceAllMapped(RegExp('[٠-٩۰-۹]'), (m) {
      final c = m[0]!.codeUnitAt(0);
      return '${c - (c >= 0x06F0 ? 0x06F0 : 0x0660)}';
    }),
  );

  @override
  Widget build(BuildContext context) {
    final descendants = widget.count - 1;
    final confirmed = descendants == 0 || _number(_typed.text) == widget.count;
    return AlertDialog(
      scrollable: true,
      title: Text('حذف «${widget.name}»؟'),
      content: descendants == 0
          ? const Text('سيتم حذف هذا الاسم وكل بياناته نهائياً. لا يمكن التراجع.')
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'سيتم حذف هذا الاسم وكل بياناته، وكذلك ذريته ($descendants) وبياناتهم نهائياً. لا يمكن التراجع.',
                ),
                const SizedBox(height: 14),
                Text(
                  'للتأكيد اكتب عدد الأسماء التي ستُحذف: ${widget.count}',
                  style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                TextField(
                  selectionWidthStyle: kTightSelection,
                  contextMenuBuilder: editMenu,
                  selectAllOnFocus: false,
                  key: const Key('delete-count'),
                  controller: _typed,
                  keyboardType: TextInputType.number,
                  inputFormatters: kWesternDigits,
                  decoration: const InputDecoration(labelText: 'عدد الأسماء'),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: confirmed ? () => Navigator.pop(context, true) : null,
          child: const Text('حذف'),
        ),
      ],
    );
  }
}
