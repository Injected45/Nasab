import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/logo.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.message});
  final String? message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const NasabLogo(size: 104),
              const SizedBox(height: 16),
              Text('نسب برعاص', style: AppTheme.brand(context, size: 34)),
              const SizedBox(height: 4),
              const Text('الأنساب • البطون • الذاكرة العائلية', style: TextStyle(color: Color(0xFFD6EBE2))),
              const SizedBox(height: 28),
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.6, color: AppColors.gold400),
              ),
              if (message != null) ...[
                const SizedBox(height: 12),
                Text(message!, style: const TextStyle(color: Color(0xFFD6EBE2), fontSize: 12.5)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
