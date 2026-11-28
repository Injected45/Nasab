import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../core/api_exception.dart';
import '../data/repositories/family_repository.dart';
import '../models/app_role.dart';
import '../models/person.dart';
import '../state/auth_store.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'person_form_screen.dart';
import 'tree_screen.dart';

void openPerson(BuildContext context, int id) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => PersonDetailScreen(personId: id)));
}

/// The person card. Tree data renders at once; the full record (private
/// fields filtered by the server, permissions in `can`) fills in after.
class PersonDetailScreen extends StatefulWidget {
  const PersonDetailScreen({super.key, required this.personId});
  final int personId;

  @override
  State<PersonDetailScreen> createState() => _PersonDetailScreenState();
}

class _PersonDetailScreenState extends State<PersonDetailScreen> {
  Person? _full;
  bool _gone = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await context.read<FamilyRepository>().person(widget.personId);
      if (mounted) {
        setState(() {
          _full = p;
          _error = null;
          _gone = false;
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _gone = e.isNotFound;
        _error = e.isNotFound ? null : e.message;
      });
    }
  }

  Future<void> _edit(Person p) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => PersonFormScreen(editing: p)));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final me = context.select<AuthStore, ({AppRole? role})>((a) => (role: a.me?.role));
    final g = store.genealogy;
    final lite = g.byId(widget.personId);
    final p = _full ?? lite;

    // Also gone when a sync removed it (e.g. merged) while this card was open.
    final removed = lite == null && store.persons.isNotEmpty;
    if (_gone || removed || p == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: EmptyHint('هذا السجل لم يعد موجوداً (ربما تم دمجه).')),
      );
    }

    final chain = g.ancestorsOf(p.id);
    final groups = g.childrenByBatn(p.id);
    final can = _full?.can;
    final fullNasab = chain.map((e) => e.firstName).join(p.gender == Gender.female ? ' بنت ' : ' بن ');

    return Scaffold(
      floatingActionButton: can != null && can.update
          ? FloatingActionButton.extended(
              heroTag: 'edit',
              backgroundColor: AppColors.gold500,
              foregroundColor: AppColors.emerald950,
              onPressed: () => _edit(_full!),
              icon: const Icon(Icons.edit_rounded),
              label: Text(can.direct ? 'تعديل' : 'اقتراح تعديل'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              pinned: true,
              expandedHeight: 250,
              backgroundColor: AppColors.emerald900,
              foregroundColor: Colors.white,
              title: Text(p.firstName),
              flexibleSpace: FlexibleSpaceBar(
                collapseMode: CollapseMode.parallax,
                background: Container(
                  decoration: const BoxDecoration(
                    gradient: AppColors.heroGradient,
                    border: Border(bottom: BorderSide(color: AppColors.gold500, width: 2)),
                  ),
                  child: SafeArea(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        PersonAvatar(p, size: 84, highlighted: true),
                        const SizedBox(height: 10),
                        Text(p.firstName, style: AppTheme.brand(context, size: 28)),
                        if (p.nickname != null) Text(p.nickname!, style: const TextStyle(color: Color(0xFFD6EBE2))),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          children: [
                            PillBadge(p.lifeLabel, tone: p.isAlive ? BadgeTone.green : BadgeTone.gold),
                            VerificationBadge(p.verification),
                            if (p.isLocked) const PillBadge('مقفل للإدارة العليا', tone: BadgeTone.neutral, icon: Icons.lock_rounded),
                          ],
                        ),
                        const SizedBox(height: 18),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                IconButton(
                  tooltip: 'تعيين كمحدد',
                  icon: Icon(store.selectedId == p.id ? Icons.push_pin_rounded : Icons.push_pin_outlined),
                  onPressed: () {
                    store.select(p.id);
                    showToast(context, 'تم تعيين ${p.firstName} كشخص محدد.');
                  },
                ),
              ],
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              sliver: SliverList.list(
                children: [
                  if (_full == null && _error == null) const LinearProgressIndicator(minHeight: 2),
                  if (_error != null) ...[
                    EmptyHint(_error!, icon: Icons.cloud_off_rounded),
                    const SizedBox(height: 8),
                  ],
                  SectionCard(
                    title: 'سلسلة النسب',
                    icon: Icons.format_quote_rounded,
                    child: Text(fullNasab, style: AppTheme.brand(context, size: 18, color: AppColors.emerald900)),
                  ),
                  const SizedBox(height: 12),
                  SectionCard(
                    title: 'البيانات الأساسية',
                    icon: Icons.badge_outlined,
                    child: Column(
                      children: [
                        InfoRow(icon: Icons.cake_outlined, label: 'الميلاد', value: '${Person.formatYear(p.birthYear)} • ${p.birthPlace ?? '—'}'),
                        if (!p.isAlive) InfoRow(icon: Icons.nights_stay_outlined, label: 'الوفاة', value: Person.formatYear(p.deathYear)),
                        InfoRow(icon: Icons.home_outlined, label: 'الإقامة', value: p.currentPlace ?? '—', masked: p.isMasked('current_place')),
                        if (p.burialPlace != null) InfoRow(icon: Icons.place_outlined, label: 'المدفن', value: p.burialPlace!),
                        if (_full != null)
                          InfoRow(icon: Icons.phone_outlined, label: 'الهاتف', value: p.phone ?? '—', masked: p.isMasked('phone')),
                        InfoRow(icon: Icons.fact_check_outlined, label: 'مصدر التوثيق', value: p.verificationSource ?? '—'),
                        InfoRow(icon: Icons.layers_outlined, label: 'الجيل', value: '${g.generationDepth(p.id)} من الجذر'),
                      ],
                    ),
                  ),
                  if (p.bio != null && p.bio!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SectionCard(
                      title: 'نبذة',
                      icon: Icons.history_edu_rounded,
                      child: Text(p.bio!, style: const TextStyle(height: 1.7, color: AppColors.ink700)),
                    ),
                  ],
                  if (_full != null && (p.narrationUrl != null || (can?.direct ?? false))) ...[
                    const SizedBox(height: 12),
                    _NarrationCard(person: _full!, canManage: can?.direct ?? false, onChanged: _load),
                  ],
                  const SizedBox(height: 12),
                  SectionCard(
                    title: 'تفريعات الذرية حسب البطون',
                    icon: Icons.call_split_rounded,
                    trailing: (can?.addChild ?? false)
                        ? TextButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => PersonFormScreen(fatherId: p.id)),
                            ),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('ابن / ابنة'),
                          )
                        : null,
                    child: groups.isEmpty
                        ? const EmptyHint('لا توجد ذرية مسجلة مباشرة تحت هذا الاسم في البيانات الحالية.')
                        : Column(children: [for (final b in groups) BatnBox(group: b)]),
                  ),
                  if (can != null && !can.update && can.reason != null) ...[
                    const SizedBox(height: 12),
                    EmptyHint(can.reason!, icon: Icons.lock_outline_rounded),
                  ],
                  if (me.role == AppRole.superAdmin) ...[
                    const SizedBox(height: 12),
                    _HistoryCard(personId: p.id),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Oral-history narration: real playback from the signed URL, and
/// upload/replace/delete for direct editors.
class _NarrationCard extends StatefulWidget {
  const _NarrationCard({required this.person, required this.canManage, required this.onChanged});
  final Person person;
  final bool canManage;
  final Future<void> Function() onChanged;

  @override
  State<_NarrationCard> createState() => _NarrationCardState();
}

class _NarrationCardState extends State<_NarrationCard> {
  AudioPlayer? _player;
  String? _loadedUrl;
  double? _uploadProgress;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    final url = widget.person.narrationUrl;
    if (url == null) return;
    final player = _player ??= AudioPlayer();
    try {
      if (player.playing) {
        await player.pause();
      } else {
        if (_loadedUrl != url) {
          await player.setUrl(url);
          _loadedUrl = url;
        }
        player.play();
      }
      setState(() {});
    } catch (_) {
      // Signed URLs expire after 30 minutes: reload the card for a fresh one.
      if (!mounted) return;
      showToast(context, 'انتهت صلاحية رابط المروية، جارٍ التحديث…');
      _loadedUrl = null;
      await widget.onChanged();
    }
  }

  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles(type: FileType.audio);
    final file = picked.firstOrNull;
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    final title = await _askTitle(widget.person.audioTitle ?? '');
    if (title == null || title.isEmpty || !mounted) return;

    setState(() => _uploadProgress = 0);
    try {
      await context.read<FamilyRepository>().uploadNarration(
            widget.person.id,
            bytes,
            file.name,
            title,
            onProgress: (v) => mounted ? setState(() => _uploadProgress = v) : null,
          );
      if (mounted) showToast(context, 'تم رفع المروية.');
      await widget.onChanged();
      if (mounted) await context.read<FamilyStore>().refresh();
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.fieldError('file') ?? e.message);
    } finally {
      if (mounted) setState(() => _uploadProgress = null);
    }
  }

  Future<String?> _askTitle(String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('عنوان المروية'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'مثال: وصية الجد')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('رفع')),
        ],
      ),
    );
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف المروية؟'),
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
    if (ok != true || !mounted) return;
    final repo = context.read<FamilyRepository>();
    try {
      await _player?.stop();
      await repo.deleteNarration(widget.person.id);
      await widget.onChanged();
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.person;
    final has = p.narrationUrl != null;
    final player = _player;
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
              if (has)
                StreamBuilder<PlayerState>(
                  stream: player?.playerStateStream,
                  builder: (_, snap) {
                    final playing = snap.data?.playing ?? false;
                    final loading = snap.data?.processingState == ProcessingState.loading ||
                        snap.data?.processingState == ProcessingState.buffering;
                    return IconButton.filled(
                      iconSize: 30,
                      style: IconButton.styleFrom(backgroundColor: AppColors.gold500, foregroundColor: AppColors.emerald950),
                      onPressed: _toggle,
                      icon: loading
                          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4))
                          : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                    );
                  },
                )
              else
                const Icon(Icons.mic_none_rounded, color: AppColors.gold400, size: 34),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('مروية صوتية', style: TextStyle(color: AppColors.gold400, fontSize: 11.5, fontWeight: FontWeight.w700)),
                    Text(
                      has ? (p.audioTitle ?? '') : 'لا توجد مروية مسجلة بعد',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                    ),
                    if (has && player != null)
                      StreamBuilder<Duration>(
                        stream: player.positionStream,
                        builder: (_, snap) {
                          final pos = snap.data ?? Duration.zero;
                          final total = player.duration ?? Duration.zero;
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: total.inMilliseconds == 0 ? 0 : pos.inMilliseconds / total.inMilliseconds,
                                    minHeight: 5,
                                    backgroundColor: Colors.white24,
                                    color: AppColors.gold400,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text('${_fmt(pos)} / ${p.audioDuration ?? _fmt(total)}',
                                    style: const TextStyle(color: Color(0xFFD6EBE2), fontSize: 11)),
                              ],
                            ),
                          );
                        },
                      )
                    else if (has)
                      Text(p.audioDuration ?? '', style: const TextStyle(color: Color(0xFFD6EBE2), fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
          if (_uploadProgress != null) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(value: _uploadProgress, color: AppColors.gold400, backgroundColor: Colors.white24),
          ],
          if (widget.canManage && _uploadProgress == null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton.icon(
                  onPressed: _upload,
                  icon: const Icon(Icons.upload_rounded, color: AppColors.gold400),
                  label: Text(has ? 'استبدال المروية' : 'رفع مروية', style: const TextStyle(color: AppColors.gold400)),
                ),
                if (has)
                  TextButton.icon(
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFD6EBE2)),
                    label: const Text('حذف', style: TextStyle(color: Color(0xFFD6EBE2))),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _fmt(Duration d) =>
      '${d.inMinutes.remainder(60).toString().padLeft(2, '0')}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';
}

/// Change history (super admin): who changed what, newest first.
class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.personId});
  final int personId;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'السجل',
      icon: Icons.history_rounded,
      child: FutureBuilder<List<AuditEntry>>(
        future: context.read<FamilyRepository>().auditLogs(personId: personId),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator(minHeight: 2);
          final items = snap.data ?? const <AuditEntry>[];
          if (snap.hasError) return const EmptyHint('تعذر تحميل السجل.');
          if (items.isEmpty) return const EmptyHint('لا توجد تغييرات مسجلة.');
          return Column(
            children: [
              for (final e in items.take(20))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.edit_note_rounded, color: AppColors.emerald700),
                  title: Text('${e.actionLabel} — ${e.userName}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    [
                      if (e.createdAt != null) '${e.createdAt!.year}/${e.createdAt!.month}/${e.createdAt!.day}',
                      if (e.after != null && e.action == 'person.updated') _changedKeys(e),
                    ].join(' • '),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static const _fieldLabels = {
    'first_name': 'الاسم',
    'nickname': 'الكنية',
    'father_id': 'الأب',
    'marriage_id': 'البطن',
    'birth_year': 'الميلاد',
    'death_year': 'الوفاة',
    'birth_place': 'مكان الميلاد',
    'current_place': 'الإقامة',
    'burial_place': 'المدفن',
    'bio': 'النبذة',
    'phone': 'الهاتف',
    'verification': 'التوثيق',
    'is_alive': 'الحالة',
  };

  static String _changedKeys(AuditEntry e) {
    final keys = <String>[
      for (final k in e.after!.keys)
        if (_fieldLabels.containsKey(k) && e.before?[k] != e.after![k]) _fieldLabels[k]!,
    ];
    return keys.isEmpty ? '' : 'تغيير: ${keys.join('، ')}';
  }
}
