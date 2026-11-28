import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTheme.brand(context, size: 24)),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          color: Color(0xFFD6EBE2),
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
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
                    Text(
                      role,
                      style: const TextStyle(
                        color: AppColors.gold400,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (offline) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded, size: 16, color: AppColors.gold400),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'وضع عدم الاتصال — آخر تحديث ${_time(syncedAt)}',
                      style: const TextStyle(color: Color(0xFFD6EBE2), fontSize: 12),
                    ),
                  ),
                ],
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
