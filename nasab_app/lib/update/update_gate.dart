import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'update_controller.dart';

/// Wraps the app: checks for updates on start and whenever the app returns to
/// the foreground, and shows the update card over everything when needed.
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.child, this.controller});
  final Widget child;
  final UpdateController? controller;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> with WidgetsBindingObserver {
  UpdateController? _c;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null || (!kIsWeb && Platform.isAndroid)) {
      _c = widget.controller ?? UpdateController();
      WidgetsBinding.instance.addObserver(this);
      _c!.check();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _c;
    if (c == null || state != AppLifecycleState.resumed) return;
    // coming back from the install-permission page: continue the install
    if (c.stage == UpdateStage.needsPermission) {
      c.start();
    } else {
      c.check();
    }
  }

  @override
  void dispose() {
    if (_c != null) WidgetsBinding.instance.removeObserver(this);
    if (widget.controller == null) _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        ListenableBuilder(
          listenable: c,
          builder: (context, _) => c.visible ? _UpdateCard(controller: c) : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _UpdateCard extends StatelessWidget {
  const _UpdateCard({required this.controller});
  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    final r = controller.release!;
    final busy = controller.stage == UpdateStage.downloading ||
        controller.stage == UpdateStage.verifying ||
        controller.stage == UpdateStage.installing;
    final String status = switch (controller.stage) {
      UpdateStage.downloading => 'جارٍ التنزيل ${(controller.progress * 100).round()}%',
      UpdateStage.verifying => 'جارٍ التحقق من الملف…',
      UpdateStage.installing => 'سيفتح مثبّت أندرويد. اضغط «تثبيت» (وعند ظهور Play Protect اضغط «تثبيت» أيضًا).',
      UpdateStage.needsPermission => 'اسمح للتطبيق بتثبيت التحديثات من الصفحة التي فُتحت، ثم ارجع.',
      UpdateStage.error => 'تعذّر التحديث. تحقق من الإنترنت وحاول مرة أخرى.',
      _ => '',
    };
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: const Color(0xE6041C14),
        child: Center(
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.system_update_rounded, size: 44, color: AppColors.emerald800),
                  const SizedBox(height: 10),
                  Text(
                    'تحديث جديد${r.versionName.isEmpty ? '' : ' ${r.versionName}'}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (r.notes.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(r.notes, textAlign: TextAlign.center),
                  ],
                  if (status.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(status, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.ink500)),
                  ],
                  if (controller.stage == UpdateStage.downloading) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: controller.progress == 0 ? null : controller.progress),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : controller.start,
                    child: Text(controller.stage == UpdateStage.error ? 'إعادة المحاولة' : 'تحديث الآن'),
                  ),
                  if (!r.mandatory && !busy) TextButton(onPressed: controller.dismiss, child: const Text('لاحقًا')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
