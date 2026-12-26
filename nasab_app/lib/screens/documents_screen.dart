import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../domain/genealogy.dart';
import '../models/app_role.dart';
import '../models/family_document.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/digits.dart';
import '../widgets/text_editing.dart';
import '../widgets/person_picker.dart';
import '../widgets/source_images_card.dart';
import 'person_detail_screen.dart';

/// No letter past [most], counted as the server counts them.
TextInputFormatter _atMost(int most) =>
    TextInputFormatter.withFunction((old, now) => now.text.runes.length > most ? old : now);

/// The names a document is linked to, as this account may see them: none above
/// كعب (owner, 2026-12-19), none that is no longer in the tree.
List<int> _shownIds(Genealogy g, FamilyDocument d) => [
  for (final id in d.personIds)
    if (g.byId(id) != null && !g.isAboveKaab(id)) id,
];

/// «الوثائق والمصادر» (owner, 2026-12-24: «مكان لرفع المصادر ليكون مصدر توثيق
/// ليراه الأعضاء»): pictures of the family's documents, such as a family tree
/// written by hand, that every member reads. The super admin adds, edits and
/// deletes them. They are kept on the device, so they open offline too.
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key});

  /// The device's picture picker: a file name and its bytes, or null when
  /// cancelled. Tests replace it (the system picker cannot run there).
  static Future<(String, Uint8List)?> Function() pick = _pickFromDevice;

  static Future<(String, Uint8List)?> _pickFromDevice() async {
    final file = (await FilePicker.pickFiles(type: FileType.image)).firstOrNull;
    return file == null ? null : (file.name, await file.readAsBytes());
  }

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  @override
  void initState() {
    super.initState();
    final store = context.read<FamilyStore>();
    WidgetsBinding.instance.addPostFrameCallback((_) => store.loadDocumentLinks());
  }

  Future<void> _refresh() async {
    final store = context.read<FamilyStore>();
    await store.refreshLists();
    await store.loadDocumentLinks();
  }

  Future<void> _add() async {
    final picked = await DocumentsScreen.pick();
    if (picked == null || !mounted) return;
    final (name, bytes) = picked;
    if (bytes.length > FamilyDocument.maxBytes) {
      showToast(context, 'الصورة أكبر من 20 ميغابايت. اختر صورة أصغر.');
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DocumentFormScreen(upload: (name, bytes))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final admin = store.role == AppRole.superAdmin;
    final docs = store.documents;
    return Scaffold(
      appBar: AppBar(title: const Text('الوثائق والمصادر')),
      floatingActionButton: admin
          ? FloatingActionButton.extended(
              key: const Key('document-add'),
              heroTag: null,
              backgroundColor: AppColors.gold500,
              foregroundColor: AppColors.emerald950,
              onPressed: _add,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('إضافة وثيقة'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            const Text(
              'صور وثائق العائلة ومخطوطاتها، مصدراً لتوثيق النسب. اضغط الوثيقة لقراءتها وتكبيرها.',
              style: TextStyle(fontSize: 12.5, color: AppColors.ink500),
            ),
            const SizedBox(height: 12),
            if (docs.isEmpty)
              EmptyHint(
                admin ? 'لا توجد وثائق بعد. أضف أول وثيقة بزر «إضافة وثيقة».' : 'لا توجد وثائق بعد.',
                icon: Icons.history_edu_rounded,
              ),
            for (final d in docs) ...[_DocumentTile(d, key: ValueKey('document-${d.id}')), const SizedBox(height: 10)],
          ],
        ),
      ),
    );
  }
}

class _DocumentTile extends StatelessWidget {
  const _DocumentTile(this.document, {super.key});
  final FamilyDocument document;

  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final names = [for (final id in _shownIds(g, document)) g.byId(id)!.firstName];
    final note = document.note;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => DocumentScreen(documentId: document.id)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 78,
                height: 100,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: AppColors.emerald900,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.gold500),
                ),
                child: SourcePicture(
                  document.picture,
                  thumb: true,
                  fit: BoxFit.cover,
                  cacheWidth: 260,
                  onMissing: () {},
                  missing: const Icon(Icons.history_edu_rounded, color: AppColors.gold400, size: 34),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(document.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    if (note != null && note.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        note,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.ink700, fontSize: 12.5, height: 1.5),
                      ),
                    ],
                    if (names.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        names.length > 4
                            ? 'الأسماء الواردة (${names.length}): ${names.take(4).join('، ')}…'
                            : 'الأسماء الواردة: ${names.join('، ')}',
                        style: const TextStyle(color: AppColors.emerald700, fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One document full screen: pinch to zoom in and read it, with what was
/// written about it and the names it tells of under it. The super admin edits
/// and deletes it from here.
class DocumentScreen extends StatefulWidget {
  const DocumentScreen({super.key, required this.documentId});
  final int documentId;

  @override
  State<DocumentScreen> createState() => _DocumentScreenState();
}

class _DocumentScreenState extends State<DocumentScreen> {
  bool _details = true;

  /// The links expire after 30 minutes: one reload for fresh ones, not a loop.
  bool _reloaded = false;

  @override
  void initState() {
    super.initState();
    final store = context.read<FamilyStore>();
    WidgetsBinding.instance.addPostFrameCallback((_) => store.loadDocumentLinks());
  }

  void _linkFailed() {
    if (_reloaded) return;
    _reloaded = true;
    final store = context.read<FamilyStore>();
    WidgetsBinding.instance.addPostFrameCallback((_) => store.loadDocumentLinks());
  }

  Future<void> _delete(FamilyDocument d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الوثيقة؟'),
        content: Text('«${d.title}» تُحذف صورتها عن جميع الأعضاء.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            key: const Key('document-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final r = await context.read<FamilyStore>().deleteDocument(d.id);
    showToastOn(messenger, r.message);
    if (r.ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final d = store.documentById(widget.documentId);
    if (d == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('هذه الوثيقة لم تعد موجودة.')));
    }
    final admin = store.role == AppRole.superAdmin;
    final g = store.genealogy;
    final ids = _shownIds(g, d);
    final note = d.note;
    final hasDetails = (note != null && note.isNotEmpty) || ids.isNotEmpty;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(d.title, style: const TextStyle(color: Colors.white, fontSize: 16)),
        actions: [
          if (hasDetails)
            IconButton(
              key: const Key('document-details'),
              tooltip: _details ? 'إخفاء التفاصيل' : 'التفاصيل',
              onPressed: () => setState(() => _details = !_details),
              icon: Icon(_details ? Icons.expand_more_rounded : Icons.info_outline_rounded),
            ),
          if (admin) ...[
            IconButton(
              key: const Key('document-edit'),
              tooltip: 'تعديل',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => DocumentFormScreen(document: d)),
              ),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              key: const Key('document-delete'),
              tooltip: 'حذف',
              onPressed: () => _delete(d),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: InteractiveViewer(
              key: const Key('document-viewer'),
              maxScale: 8,
              child: SizedBox.expand(
                child: SourcePicture(
                  d.picture,
                  fit: BoxFit.contain,
                  onMissing: _linkFailed,
                  missing: const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'تعذّر تحميل الصورة. ارجع وافتحها من جديد عند الاتصال.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (hasDetails && _details)
            Container(
              width: double.infinity,
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.35),
              decoration: const BoxDecoration(
                gradient: AppColors.heroGradient,
                border: Border(top: BorderSide(color: AppColors.gold500)),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (note != null && note.isNotEmpty)
                        Text(note, style: const TextStyle(color: Colors.white, height: 1.6)),
                      if (ids.isNotEmpty) ...[
                        if (note != null && note.isNotEmpty) const SizedBox(height: 10),
                        const Text(
                          'الأسماء الواردة فيها',
                          style: TextStyle(color: AppColors.gold400, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final id in ids)
                              ActionChip(
                                key: ValueKey('document-person-$id'),
                                label: Text(g.shownNasabOf(id, limit: 3)),
                                onPressed: () => openPerson(context, id),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A new document ([upload]: the picture chosen) or an edit of [document]:
/// its title, what is known of it, and the names it tells of.
class DocumentFormScreen extends StatefulWidget {
  const DocumentFormScreen({super.key, this.upload, this.document})
    : assert((upload == null) != (document == null));
  final (String, Uint8List)? upload;
  final FamilyDocument? document;

  @override
  State<DocumentFormScreen> createState() => _DocumentFormScreenState();
}

class _DocumentFormScreenState extends State<DocumentFormScreen> {
  late final _title = TextEditingController(text: widget.document?.title);
  late final _note = TextEditingController(text: widget.document?.note);
  late List<int> _ids = [...?widget.document?.personIds];
  String? _titleError;
  double? _progress;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _addName() async {
    final store = context.read<FamilyStore>();
    final id = await pickPerson(
      context,
      persons: [for (final p in store.persons) if (!_ids.contains(p.id)) p],
      title: 'اختر اسماً ورد في الوثيقة',
    );
    if (id == null || !mounted) return;
    setState(() => _ids = [..._ids, id]);
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _titleError = 'اكتب عنوان الوثيقة.');
      return;
    }
    final note = _note.text.trim();
    final store = context.read<FamilyStore>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _saving = true;
      _titleError = null;
    });
    final StoreResult r;
    if (widget.upload case (final name, final bytes)) {
      setState(() => _progress = 0);
      r = await store.uploadDocument(
        bytes,
        name,
        title: title,
        note: note.isEmpty ? null : note,
        personIds: _ids,
        onProgress: (v) => mounted ? setState(() => _progress = v) : null,
      );
    } else {
      final d = widget.document!;
      final changes = {
        if (title != d.title) 'title': title,
        if (note != (d.note ?? '')) 'note': note.isEmpty ? null : note,
        if (!_sameIds(_ids, d.personIds)) 'person_ids': _ids,
      };
      if (changes.isEmpty) {
        navigator.pop();
        return;
      }
      r = await store.updateDocument(d.id, changes);
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _progress = null;
    });
    showToastOn(messenger, r.message);
    if (r.ok) navigator.pop();
  }

  static bool _sameIds(List<int> a, List<int> b) => ({...a}.length == {...b}.length) && a.toSet().containsAll(b);

  @override
  Widget build(BuildContext context) {
    final g = context.select<FamilyStore, Genealogy>((s) => s.genealogy);
    final upload = widget.upload;
    final picture = widget.document?.picture;
    final ids = [for (final id in _ids) if (g.byId(id) != null && !g.isAboveKaab(id)) id];
    return Scaffold(
      appBar: AppBar(title: Text(upload != null ? 'وثيقة جديدة' : 'تعديل الوثيقة')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: Container(
              height: 180,
              width: 260,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.emerald900,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.gold500),
              ),
              child: upload != null
                  ? Image.memory(upload.$2, fit: BoxFit.contain, cacheWidth: 600)
                  : SourcePicture(
                      picture!,
                      fit: BoxFit.contain,
                      cacheWidth: 600,
                      onMissing: () {},
                      missing: const Icon(Icons.history_edu_rounded, color: AppColors.gold400, size: 40),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            selectionWidthStyle: kTightSelection,
            contextMenuBuilder: editMenu,
            selectAllOnFocus: false,
            key: const Key('document-title'),
            controller: _title,
            inputFormatters: [...kWesternDigits, _atMost(FamilyDocument.maxTitle)],
            decoration: InputDecoration(
              labelText: 'عنوان الوثيقة',
              hintText: 'مثال: مشجرة العائلة بخط اليد',
              errorText: _titleError,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            selectionWidthStyle: kTightSelection,
            contextMenuBuilder: editMenu,
            selectAllOnFocus: false,
            key: const Key('document-note'),
            controller: _note,
            minLines: 3,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
            inputFormatters: [...kWesternDigits, _atMost(FamilyDocument.maxNote)],
            decoration: const InputDecoration(
              labelText: 'نبذة عنها (اختياري)',
              hintText: 'من كتبها، ومتى، وأين وُجدت',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'الأسماء الواردة فيها',
            icon: Icons.people_alt_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'تظهر الوثيقة أيضاً في بطاقة كل اسم تختاره، تحت «صور المصادر».',
                  style: TextStyle(fontSize: 12, color: AppColors.ink500),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final id in ids)
                      InputChip(
                        key: ValueKey('document-name-$id'),
                        label: Text(g.shownNasabOf(id, limit: 3)),
                        deleteIcon: const Icon(Icons.close_rounded, size: 18),
                        deleteButtonTooltipMessage: 'إزالة',
                        onDeleted: () => setState(() => _ids = [for (final x in _ids) if (x != id) x]),
                      ),
                  ],
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const Key('document-add-name'),
                    onPressed: _saving ? null : _addName,
                    icon: const Icon(Icons.person_add_alt_1_outlined),
                    label: const Text('إضافة اسم'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_progress != null) ...[
            LinearProgressIndicator(value: _progress, color: AppColors.gold500),
            const SizedBox(height: 12),
          ],
          FilledButton.icon(
            key: const Key('document-save'),
            onPressed: _saving ? null : _save,
            icon: Icon(upload != null ? Icons.cloud_upload_outlined : Icons.check_rounded),
            label: Text(upload != null ? 'رفع الوثيقة' : 'حفظ'),
          ),
        ],
      ),
    );
  }
}
