import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/unsent_screen.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import 'logo.dart';

/// The way back in a header: small and light, at the far end of a line, so that
/// it takes nothing from the logo and the name (owner, 2026-12-26).
class HeaderBackButton extends StatelessWidget {
  const HeaderBackButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  /// The room it takes, and where a finger finds it; the circle is smaller.
  static const size = 44.0;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: 'رجوع',
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: size, height: size),
    style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    icon: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: 0.08),
        border: Border.all(color: AppColors.gold400.withValues(alpha: 0.6)),
      ),
      child: const Icon(Icons.arrow_back_rounded, size: 20, color: AppColors.gold400),
    ),
  );
}

/// Emerald gradient header with gold rule used at the top of every tab.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.titleSize = 26,
    this.longTitle = false,
    this.subtitle,
    this.bottom,
    this.onBack,
  });
  final String title;

  /// The title's largest size: a long one is written smaller, to fit its line.
  final double titleSize;

  /// For a person's name: where it would come out too small beside the logo, it
  /// takes the whole width under it.
  final bool longTitle;
  final String? subtitle;
  final Widget? bottom;

  /// When set, a back arrow is shown at the end of the title's line: the logo
  /// comes first, then the title (owner, 2026-12-26).
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final offline = context.select<FamilyStore, bool>((s) => s.offline);
    final syncedAt = context.select<FamilyStore, DateTime?>((s) => s.syncedAt);
    final unsent = context.select<FamilyStore, int>((s) => s.unsentCount);
    final refused = context.select<FamilyStore, int>((s) => s.refusedCount);
    final lines = [
      if (offline) 'وضع عدم الاتصال — آخر تحديث ${_time(syncedAt)}',
      if (unsent > 0) 'تعديلات بانتظار الإرسال: $unsent',
      if (refused > 0) 'تعديلات تحتاج مراجعتك: $refused',
    ];
    return Container(
      decoration: const BoxDecoration(
        gradient: AppColors.headerGradient,
        border: Border(bottom: BorderSide(color: AppColors.gold500, width: 2)),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        18,
        MediaQuery.paddingOf(context).top + 14,
        18,
        18,
      ),
      // The title beside the logo, whole on one line even with the phone's font
      // enlarged, then the subtitle. What the account may do is written in
      // «الإدارة» alone (owner, 2026-12-26).
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(builder: _titleRow),
          if (subtitle != null) ...[
            const SizedBox(height: 10),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFD6EBE2),
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (lines.isNotEmpty) ...[
            const SizedBox(height: 10),
            Material(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: const Key('connection-strip'),
                borderRadius: BorderRadius.circular(10),
                onTap: unsent + refused == 0 ? null : () => openUnsent(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        offline ? Icons.cloud_off_rounded : Icons.cloud_upload_outlined,
                        size: 16,
                        color: AppColors.gold400,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          lines.join('\n'),
                          style: const TextStyle(color: Color(0xFFD6EBE2), fontSize: 12),
                        ),
                      ),
                      if (unsent + refused > 0)
                        const Icon(Icons.chevron_left_rounded, size: 18, color: AppColors.gold400),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (bottom != null) ...[const SizedBox(height: 16), bottom!],
        ],
      ),
    );
  }

  static const _logo = 66.0;

  /// Letters smaller than this are hard to read.
  static const _smallest = 17.0;

  Widget _titleRow(BuildContext context, BoxConstraints box) {
    // One line that shrinks rather than breaking or losing its end.
    Widget line(String text, double size) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text(text, maxLines: 1, style: AppTheme.brand(context, size: size)),
    );
    final below = longTitle && _sizeIn(context, box.maxWidth - _logo - 12 - (onBack == null ? 0 : 8 + HeaderBackButton.size)) < _smallest;
    final row = Row(
      children: [
        const NasabLogo(size: _logo),
        const SizedBox(width: 12),
        Expanded(child: below ? line('نسب برعاص', 20) : line(title, titleSize)),
        if (onBack != null) ...[const SizedBox(width: 8), HeaderBackButton(onPressed: onBack!)],
      ],
    );
    if (!below) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [row, const SizedBox(height: 10), line(title, titleSize)],
    );
  }

  /// How large the letters of the title come out in [width].
  double _sizeIn(BuildContext context, double width) {
    final painter = TextPainter(
      text: TextSpan(text: title, style: DefaultTextStyle.of(context).style.merge(AppTheme.brand(context, size: titleSize))),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final natural = painter.width;
    painter.dispose();
    final full = MediaQuery.textScalerOf(context).scale(titleSize);
    return natural <= width ? full : full * width / natural;
  }

  static String _time(DateTime? t) {
    if (t == null) return 'غير معروف';
    final now = DateTime.now();
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return DateUtils.isSameDay(t, now) ? 'اليوم $hm' : '${t.year}/${t.month}/${t.day} $hm';
  }
}
