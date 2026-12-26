import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../domain/genealogy.dart';
import '../models/person.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import 'common.dart';
import 'digits.dart';
import 'text_editing.dart';

/// Opens a searchable bottom sheet and returns the chosen person's id. The names
/// above كعب are not offered (owner, 2026-12-19).
Future<int?> pickPerson(
  BuildContext context, {
  required List<Person> persons,
  String title = 'اختر شخصاً',
  int? excludeId,
}) {
  final g = context.read<FamilyStore>().genealogy;
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.sand50,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _PickerSheet(
      title: title,
      persons: persons.where((p) => p.id != excludeId && !g.isAboveKaab(p.id)).toList(),
    ),
  );
}

class _PickerSheet extends StatefulWidget {
  const _PickerSheet({required this.title, required this.persons});
  final String title;
  final List<Person> persons;

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final g = context.read<FamilyStore>().genealogy;
    final list = _q.isEmpty
        ? widget.persons
        : widget.persons
              .where(
                (p) =>
                    p.firstName.contains(_q) ||
                    (p.nickname?.contains(_q) ?? false) ||
                    g.shownNasabOf(p.id, limit: 6).contains(_q),
              )
              .toList();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, controller) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Text(
                widget.title,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                selectionWidthStyle: kTightSelection,
                contextMenuBuilder: editMenu,
                selectAllOnFocus: false,
                inputFormatters: kWesternDigits,
                autofocus: false,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'ابحث بالاسم أو اللقب...',
                ),
                onChanged: (v) => setState(() => _q = v.trim()),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: EmptyHint('لا توجد نتائج مطابقة.'))
                  : ListView.builder(
                      controller: controller,
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final p = list[i];
                        return ListTile(
                          leading: PersonAvatar(p, size: 40),
                          title: Text(
                            g.nameOf(p),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            personLineage(g, p),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Text(
                            '#${p.id}',
                            style: const TextStyle(color: AppColors.ink500),
                          ),
                          onTap: () => Navigator.pop(context, p.id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «فلان فلان فلان» (the fathers, and the nickname): what tells two people of the
/// same first name apart. It ends at كعب.
String personLineage(Genealogy g, Person p) {
  final full = g.shownNasabOf(p.id, limit: 5);
  final own = g.nameOf(p);
  final rest = full.length > own.length
      ? full.substring(own.length).trim()
      : '';
  final nick = (p.nickname == null || p.nickname!.isEmpty)
      ? ''
      : '(${p.nickname}) ';
  final line = '$nick$rest'.trim();
  return line.isEmpty ? '—' : line;
}

/// A tappable field that shows the selected person and opens [pickPerson].
class PersonField extends StatelessWidget {
  const PersonField({
    super.key,
    required this.label,
    required this.persons,
    required this.value,
    required this.onChanged,
    this.excludeId,
  });

  final String label;
  final List<Person> persons;
  final int? value;
  final ValueChanged<int> onChanged;
  final int? excludeId;

  @override
  Widget build(BuildContext context) {
    final selected = persons.where((p) => p.id == value).firstOrNull;
    final g = context.read<FamilyStore>().genealogy;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        final id = await pickPerson(
          context,
          persons: persons,
          title: label,
          excludeId: excludeId,
        );
        if (id != null) onChanged(id);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.unfold_more_rounded),
        ),
        child: Row(
          children: [
            if (selected != null) ...[
              PersonAvatar(selected, size: 28),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    selected == null ? 'اختر...' : g.nameOf(selected),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (selected != null)
                    Text(
                      personLineage(g, selected),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.ink500,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
