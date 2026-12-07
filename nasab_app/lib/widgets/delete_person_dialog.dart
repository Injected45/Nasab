import 'package:flutter/material.dart';

import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';

/// Asks before deleting [p] with its whole branch, naming how many of his or
/// her descendants go with it. Shared by the person page and the family editor
/// so both say the same thing. True when confirmed.
Future<bool> confirmDeletePerson(BuildContext context, FamilyStore store, Person p) async {
  final descendants = store.branchIds(p.id).length - 1;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('حذف «${store.genealogy.nameOf(p)}»؟'),
      content: Text(
        descendants == 0
            ? 'سيتم حذف هذا الاسم وكل بياناته نهائياً. لا يمكن التراجع.'
            : 'سيتم حذف هذا الاسم وكل بياناته، وكذلك ذريته ($descendants) وبياناتهم نهائياً. لا يمكن التراجع.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('حذف'),
        ),
      ],
    ),
  );
  return ok == true;
}
