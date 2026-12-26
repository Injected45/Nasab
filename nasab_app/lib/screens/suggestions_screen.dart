import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/api_exception.dart';
import '../models/family_event.dart' show FamilyEvent;
import '../models/suggestion.dart';
import '../state/family_store.dart';
import '../state/outbox.dart' show isLocalId;
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/digits.dart';
import '../widgets/text_editing.dart';

/// No letter past [most], counted as the server counts them.
TextInputFormatter _atMost(int most) =>
    TextInputFormatter.withFunction((old, now) => Suggestion.letters(now.text) > most ? old : now);

String _counter(TextEditingController c, int most) => '${Suggestion.letters(c.text)}/$most';

/// Reads the lists again once the screen is up: answers and new suggestions
/// may have come since.
void _reloadSoon(BuildContext context) {
  final store = context.read<FamilyStore>();
  WidgetsBinding.instance.addPostFrameCallback((_) => store.refreshLists());
}

/// «مقترحاتي» (owner, 2026-12-23): opens on a new one (the title, the
/// suggestion under it), then what he sent before, where each stands and its
/// answer.
class MySuggestionsScreen extends StatefulWidget {
  const MySuggestionsScreen({super.key});

  @override
  State<MySuggestionsScreen> createState() => _MySuggestionsScreenState();
}

class _MySuggestionsScreenState extends State<MySuggestionsScreen> {
  @override
  void initState() {
    super.initState();
    _reloadSoon(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final mine = store.suggestions;
    return Scaffold(
      appBar: AppBar(title: const Text('مقترحاتي')),
      body: RefreshIndicator(
        onRefresh: store.refreshLists,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            const _SuggestionForm(),
            const SizedBox(height: 16),
            if (mine.isNotEmpty) ...[
              Text('ما أرسلته', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
            ],
            for (final s in mine) ...[SuggestionCard(s, forAdmin: false), const SizedBox(height: 10)],
          ],
        ),
      ),
    );
  }
}

/// A title of 30 letters at most and a suggestion of 400. Emptied once it is
/// sent (or kept on the device), for the next one.
class _SuggestionForm extends StatefulWidget {
  const _SuggestionForm();

  @override
  State<_SuggestionForm> createState() => _SuggestionFormState();
}

class _SuggestionFormState extends State<_SuggestionForm> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  Map<String, List<String>> _errors = const {};
  bool _sending = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _errors = const {};
    });
    try {
      final done = await context.read<FamilyStore>().sendSuggestion(title: _title.text, body: _body.text);
      if (!mounted) return;
      showToast(context, done);
      FocusScope.of(context).unfocus();
      setState(() {
        _sending = false;
        _title.clear();
        _body.clear();
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _errors = e.fieldErrors;
      });
      if (e.fieldErrors.isEmpty) showToast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    String? err(String k) => _errors[k]?.firstOrNull;
    return SectionCard(
      title: 'مقترح جديد',
      icon: Icons.edit_note_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'يصل إلى الإدارة، وترى هنا متى قرأته وردّها عليه.',
            style: TextStyle(fontSize: 12.5, color: AppColors.ink500),
          ),
          const SizedBox(height: 10),
          TextField(
            selectionWidthStyle: kTightSelection,
            contextMenuBuilder: editMenu,
            selectAllOnFocus: false,
            key: const Key('suggestion-title'),
            controller: _title,
            inputFormatters: [...kWesternDigits, _atMost(Suggestion.maxTitle)],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'عنوان المقترح',
              errorText: err('title'),
              counterText: _counter(_title, Suggestion.maxTitle),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            selectionWidthStyle: kTightSelection,
            contextMenuBuilder: editMenu,
            selectAllOnFocus: false,
            key: const Key('suggestion-body'),
            controller: _body,
            minLines: 5,
            maxLines: 10,
            keyboardType: TextInputType.multiline,
            inputFormatters: [...kWesternDigits, _atMost(Suggestion.maxBody)],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'المقترح',
              alignLabelWithHint: true,
              errorText: err('body'),
              counterText: _counter(_body, Suggestion.maxBody),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _sending ? null : _send,
            icon: const Icon(Icons.send_rounded),
            label: const Text('إرسال'),
          ),
        ],
      ),
    );
  }
}

/// «مقترحات الأعضاء» (owner, 2026-12-23): every suggestion, newest first, for
/// the administration to read, follow up and answer.
class MemberSuggestionsScreen extends StatefulWidget {
  const MemberSuggestionsScreen({super.key});

  @override
  State<MemberSuggestionsScreen> createState() => _MemberSuggestionsScreenState();
}

class _MemberSuggestionsScreenState extends State<MemberSuggestionsScreen> {
  @override
  void initState() {
    super.initState();
    _reloadSoon(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FamilyStore>();
    final all = store.suggestions;
    return Scaffold(
      appBar: AppBar(title: const Text('مقترحات الأعضاء')),
      body: RefreshIndicator(
        onRefresh: store.refreshLists,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (all.isEmpty) const EmptyHint('لا توجد مقترحات من الأعضاء بعد.'),
            for (final s in all) ...[
              SuggestionCard(
                s,
                forAdmin: true,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _SuggestionDetail(id: s.id))),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

/// One suggestion whole. Opening it marks it read; the administration follows
/// it up and answers it here.
class _SuggestionDetail extends StatefulWidget {
  const _SuggestionDetail({required this.id});
  final int id;

  @override
  State<_SuggestionDetail> createState() => _SuggestionDetailState();
}

class _SuggestionDetailState extends State<_SuggestionDetail> {
  late final TextEditingController _reply;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final store = context.read<FamilyStore>();
    _reply = TextEditingController(text: store.suggestionById(widget.id)?.reply);
    if (store.suggestionById(widget.id)?.status == SuggestionStatus.fresh) {
      WidgetsBinding.instance.addPostFrameCallback((_) => store.markSuggestion(widget.id));
    }
  }

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _mark({bool done = false, String? reply}) async {
    setState(() => _busy = true);
    final r = await context.read<FamilyStore>().markSuggestion(widget.id, done: done, reply: reply);
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(context, r.message);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<FamilyStore>().suggestionById(widget.id);
    return Scaffold(
      appBar: AppBar(title: Text(s?.title ?? 'المقترح')),
      body: s == null
          ? const Center(child: EmptyHint('هذا المقترح لم يعد موجوداً.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SuggestionCard(s, forAdmin: true, whole: true),
                const SizedBox(height: 16),
                TextField(
                  selectionWidthStyle: kTightSelection,
                  contextMenuBuilder: editMenu,
                  selectAllOnFocus: false,
                  key: const Key('suggestion-reply'),
                  controller: _reply,
                  minLines: 3,
                  maxLines: 8,
                  keyboardType: TextInputType.multiline,
                  inputFormatters: [...kWesternDigits, _atMost(Suggestion.maxReply)],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'الرد على العضو',
                    alignLabelWithHint: true,
                    counterText: _counter(_reply, Suggestion.maxReply),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _busy || _reply.text.trim() == (s.reply ?? '') ? null : () => _mark(reply: _reply.text),
                  icon: const Icon(Icons.reply_rounded),
                  label: const Text('حفظ الرد'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy || s.status == SuggestionStatus.done ? null : () => _mark(done: true),
                  icon: const Icon(Icons.task_alt_rounded),
                  label: Text(s.status == SuggestionStatus.done ? 'تمت متابعة المقترح' : 'تمت المتابعة'),
                ),
              ],
            ),
    );
  }
}

/// A suggestion with where it stands: as its author reads it, or as the
/// administration does ([forAdmin]: with the author's name). [whole]: the
/// text in full.
class SuggestionCard extends StatelessWidget {
  const SuggestionCard(this.s, {super.key, required this.forAdmin, this.onTap, this.whole = false});
  final Suggestion s;
  final bool forAdmin;
  final VoidCallback? onTap;
  final bool whole;

  @override
  Widget build(BuildContext context) {
    final (label, color) = isLocalId(s.id)
        ? ('محفوظ على الجهاز', AppColors.ink500)
        : (
            forAdmin ? s.status.adminLabel : s.status.authorLabel,
            switch (s.status) {
              SuggestionStatus.fresh => AppColors.gold600,
              SuggestionStatus.read => AppColors.emerald700,
              SuggestionStatus.done => AppColors.emerald900,
            },
          );
    final short = forAdmin && !whole;
    final about = [
      if (forAdmin && (s.authorName ?? '').isNotEmpty) s.authorName!,
      if (s.createdAt != null) FamilyEvent.relativeDate(s.createdAt),
    ].join(' • ');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: forAdmin && s.status == SuggestionStatus.fresh ? FontWeight.w900 : FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              if (about.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(about, style: const TextStyle(fontSize: 12, color: AppColors.ink500)),
              ],
              const SizedBox(height: 8),
              Text(
                s.body,
                maxLines: short ? 3 : null,
                overflow: short ? TextOverflow.ellipsis : null,
                style: const TextStyle(height: 1.6),
              ),
              if (s.reply != null && !short) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.emerald100.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'رد الإدارة',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.emerald800),
                      ),
                      const SizedBox(height: 2),
                      Text(s.reply!, style: const TextStyle(height: 1.6)),
                    ],
                  ),
                ),
              ] else if (s.reply != null) ...[
                const SizedBox(height: 6),
                const Text('تم الرد', style: TextStyle(fontSize: 11.5, color: AppColors.emerald700)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
