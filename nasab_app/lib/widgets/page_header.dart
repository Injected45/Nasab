import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/unsent_screen.dart';
import '../state/auth_store.dart';
import '../state/family_store.dart';
import '../theme/app_theme.dart';
import 'logo.dart';

/// Emerald gradient header with gold rule used at the top of every tab.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.bottom,
    this.onBack,
  });
  final String title;
  final String? subtitle;
  final Widget? bottom;

  /// When set, a back arrow is shown at the start of the header.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final role = context.select<AuthStore, String>((a) => a.me?.roleLabel ?? '');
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
        gradient: AppColors.heroGradient,
        border: Border(bottom: BorderSide(color: AppColors.gold500, width: 2)),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        18,
        MediaQuery.paddingOf(context).top + 14,
        18,
        18,
      ),
      // Two lines, each whole on one line even with the phone's font enlarged:
      // the title beside the logo, then the subtitle with the account's role.
      // (The role once sat beside the title and broke it, and the subtitle, in two.)
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (onBack != null) ...[
                IconButton.filled(
                  onPressed: onBack,
                  tooltip: 'رجوع',
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.gold500,
                    foregroundColor: AppColors.emerald950,
                  ),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: 10),
              ],
              const NasabLogo(size: 44),
              const SizedBox(width: 12),
              Expanded(
                // A title too long for the line shrinks rather than breaking.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    title,
                    maxLines: 1,
                    style: AppTheme.brand(context, size: 24),
                  ),
                ),
              ),
            ],
          ),
          if (subtitle != null || role.isNotEmpty) ...[
          const SizedBox(height: 10),
          // Side by side when both fit, else the role goes under the subtitle.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              if (subtitle != null)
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
              if (role.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.gold500.withValues(alpha: 0.16),
                    border: Border.all(
                      color: AppColors.gold400.withValues(alpha: 0.5),
                    ),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.verified_user_rounded,
                        size: 14,
                        color: AppColors.gold400,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          role,
                          style: const TextStyle(
                            color: AppColors.gold400,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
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

  static String _time(DateTime? t) {
    if (t == null) return 'غير معروف';
    final now = DateTime.now();
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return DateUtils.isSameDay(t, now) ? 'اليوم $hm' : '${t.year}/${t.month}/${t.day} $hm';
  }
}
