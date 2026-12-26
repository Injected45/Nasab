import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/family_document.dart';
import '../models/person.dart';
import '../screens/documents_screen.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import 'common.dart';
import 'digits.dart';
import 'text_editing.dart';

/// The largest picture the server accepts (15 MB).
const kMaxSourceImageBytes = 15 * 1024 * 1024;

/// Pictures kept as sources for a person: a page of a book or magazine that
/// tells of him (owner, 2026-12-13: «رفع صورة لتكون بمثابة مصدر كمثل
/// المرويات»). A tap opens one full screen to read it.
class SourceImagesCard extends StatefulWidget {
  const SourceImagesCard({super.key, required this.person, required this.canManage, required this.onChanged});
  final Person person;
  final bool canManage;

  /// Reloads the person card (new pictures, fresh links).
  final Future<void> Function() onChanged;

  /// The device's picture picker: a file name and its bytes, or null when
  /// cancelled. Tests replace it (the system picker cannot run there).
  static Future<(String, Uint8List)?> Function() pick = _pickFromDevice;

  static Future<(String, Uint8List)?> _pickFromDevice() async {
    final file = (await FilePicker.pickFiles(type: FileType.image)).firstOrNull;
    return file == null ? null : (file.name, await file.readAsBytes());
  }

  @override
  State<SourceImagesCard> createState() => _SourceImagesCardState();
}

class _SourceImagesCardState extends State<SourceImagesCard> {
  double? _uploadProgress;

  /// The links expire after 30 minutes: one reload for fresh ones, not a loop.
  bool _reloaded = false;

  void _linkFailed() {
    if (_reloaded) return;
    _reloaded = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onChanged();
    });
  }

  bool _documentsReloaded = false;

  void _documentLinkFailed() {
    if (_documentsReloaded) return;
    _documentsReloaded = true;
    final store = context.read<FamilyStore>();
    WidgetsBinding.instance.addPostFrameCallback((_) => store.loadDocumentLinks());
  }

  @override
  void initState() {
    super.initState();
    // A device that keeps no files (the web) reads the documents by link.
    final store = context.read<FamilyStore>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && store.documentsOf(widget.person.id).isNotEmpty) store.loadDocumentLinks();
    });
  }

  Future<void> _upload() async {
    final picked = await SourceImagesCard.pick();
    if (picked == null || !mounted) return;
    final (name, bytes) = picked;
    if (bytes.length > kMaxSourceImageBytes) {
      showToast(context, 'الصورة أكبر من 15 ميغابايت. اختر صورة أصغر.');
      return;
    }
    final title = await showDialog<String>(context: context, builder: (_) => const _SourceTitleDialog());
    if (title == null || title.isEmpty || !mounted) return;

    setState(() => _uploadProgress = 0);
    final r = await context.read<FamilyStore>().uploadImage(
      widget.person.id,
      bytes,
      name,
      title,
      onProgress: (v) => mounted ? setState(() => _uploadProgress = v) : null,
    );
    if (!mounted) return;
    setState(() => _uploadProgress = null);
    showToast(context, r.message);
    if (r.ok) await widget.onChanged();
  }

  Future<void> _open(SourceImage image) async {
    final delete = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SourceImageScreen(image: image, canDelete: widget.canManage, onError: _linkFailed),
      ),
    );
    if (delete != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final r = await context.read<FamilyStore>().deleteImage(widget.person.id, image.id);
    showToastOn(messenger, r.message);
    if (r.ok) await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.person.images;
    // «الوثائق والمصادر» that name him (owner, 2026-12-24), to read only:
    // they are changed from their own page.
    final documents = context.watch<FamilyStore>().documentsOf(widget.person.id);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.gold500.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.photo_library_outlined, color: AppColors.gold400, size: 34),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'صور المصادر',
                      style: TextStyle(color: AppColors.gold400, fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      images.isEmpty && documents.isEmpty
                          ? 'لا توجد صور مصادر بعد'
                          : 'من الكتب والمجلات والوثائق — اضغط الصورة لقراءتها',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (images.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final image in images)
                  _Thumbnail(
                    key: ValueKey('source-image-${image.id}'),
                    image: image,
                    onTap: () => _open(image),
                    onError: _linkFailed,
                  ),
              ],
            ),
          ],
          if (documents.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'من الوثائق والمصادر',
              style: TextStyle(color: AppColors.gold400, fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final d in documents)
                  _Thumbnail(
                    key: ValueKey('person-document-${d.id}'),
                    image: d.picture,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => DocumentScreen(documentId: d.id)),
                    ),
                    onError: _documentLinkFailed,
                  ),
              ],
            ),
          ],
          if (_uploadProgress != null) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(value: _uploadProgress, color: AppColors.gold400, backgroundColor: Colors.white24),
          ],
          if (widget.canManage && _uploadProgress == null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _upload,
                icon: const Icon(Icons.add_photo_alternate_outlined, color: AppColors.gold400),
                label: const Text('رفع صورة', style: TextStyle(color: AppColors.gold400)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// [image] from the device's own copy when there is one, else from the server
/// (also a document's, through [FamilyDocument.picture]).
///
/// The server sends light copies (owner, 2026-12-25: «صور المصادر بطيئة جداً»):
/// with [thumb], a small box (a list, the card) shows the thumbnail; the large
/// picture shows its thumbnail until it has come.
///
/// [onMissing] is called for a link that failed (it may have expired); with
/// neither a copy nor a link there is nothing to load again.
class SourcePicture extends StatelessWidget {
  const SourcePicture(
    this.image, {
    super.key,
    required this.fit,
    required this.missing,
    required this.onMissing,
    this.cacheWidth,
    this.thumb = false,
  });
  final SourceImage image;
  final BoxFit fit;
  final Widget missing;
  final VoidCallback onMissing;
  final int? cacheWidth;
  final bool thumb;

  @override
  Widget build(BuildContext context) {
    // A copy on the device comes before a link, even the larger one.
    final path = thumb ? image.thumbPath ?? image.path : image.path;
    final url = thumb ? image.thumbUrl ?? image.url : image.url;
    const spinner = Center(child: CircularProgressIndicator());
    final small = thumb ? null : image.thumbPath ?? image.thumbUrl;
    final Widget waiting = small == null
        ? spinner
        : Stack(
            key: const Key('picture-waiting'),
            fit: StackFit.expand,
            children: [
              image.thumbPath != null
                  ? Image.file(File(small), fit: fit, errorBuilder: (_, _, _) => const SizedBox.shrink())
                  : Image.network(small, fit: fit, errorBuilder: (_, _, _) => const SizedBox.shrink()),
              spinner,
            ],
          );
    Widget online() => url == null
        ? missing
        : Image.network(
            url,
            fit: fit,
            cacheWidth: cacheWidth,
            frameBuilder: (_, child, frame, synchronous) => frame == null && !synchronous ? waiting : child,
            errorBuilder: (_, _, _) {
              onMissing();
              return missing;
            },
          );
    if (path == null) return online();
    return Image.file(File(path), fit: fit, cacheWidth: cacheWidth, errorBuilder: (_, _, _) => online());
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({super.key, required this.image, required this.onTap, required this.onError});
  final SourceImage image;
  final VoidCallback onTap;
  final VoidCallback onError;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 96,
    child: InkWell(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            height: 120,
            width: 96,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white10,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.gold500),
            ),
            child: SourcePicture(
              image,
              thumb: true,
              fit: BoxFit.cover,
              cacheWidth: 300,
              onMissing: onError,
              missing: const Icon(Icons.broken_image_outlined, color: AppColors.gold400),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            image.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFD6EBE2), fontSize: 11, height: 1.4),
          ),
        ],
      ),
    ),
  );
}

/// One source picture, full screen; pinch to zoom in and read the page. Pops
/// true when the viewer asked to delete it.
class SourceImageScreen extends StatelessWidget {
  const SourceImageScreen({super.key, required this.image, required this.canDelete, required this.onError});
  final SourceImage image;
  final bool canDelete;
  final VoidCallback onError;

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الصورة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text(image.title, style: const TextStyle(color: Colors.white, fontSize: 16)),
      actions: [
        if (canDelete)
          IconButton(
            tooltip: 'حذف',
            onPressed: () => _delete(context),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
      ],
    ),
    body: InteractiveViewer(
      maxScale: 8,
      child: SizedBox.expand(
        child: SourcePicture(
          image,
          fit: BoxFit.contain,
          onMissing: onError,
          missing: const Center(
            child: Text('تعذّر تحميل الصورة. ارجع وافتحها من جديد.', style: TextStyle(color: Colors.white)),
          ),
        ),
      ),
    ),
  );
}

/// The source's name, asked before the upload. Pops the trimmed text.
class _SourceTitleDialog extends StatefulWidget {
  const _SourceTitleDialog();

  @override
  State<_SourceTitleDialog> createState() => _SourceTitleDialogState();
}

class _SourceTitleDialogState extends State<_SourceTitleDialog> {
  final _title = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('اسم المصدر'),
    content: TextField(
      selectionWidthStyle: kTightSelection,
      contextMenuBuilder: editMenu,
      selectAllOnFocus: false,
      key: const Key('source-title'),
      controller: _title,
      autofocus: true,
      maxLength: 150,
      inputFormatters: kWesternDigits,
      decoration: const InputDecoration(hintText: 'مثال: اسم الكتاب أو المجلة والصفحة'),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
      FilledButton(onPressed: () => Navigator.pop(context, _title.text.trim()), child: const Text('رفع')),
    ],
  );
}
