import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'chat/chat_session.dart';
import 'chat/chat_store.dart';
import 'screens/auth_gate.dart';
import 'screens/home_shell.dart';
import 'screens/session_scope.dart';
import 'state/auth_store.dart';
import 'state/family_store.dart';
import 'theme/app_theme.dart';
import 'update/update_gate.dart';
import 'widgets/digits.dart';
import 'widgets/text_editing.dart';

class NasabApp extends StatelessWidget {
  const NasabApp({super.key, required this.auth, required this.store, this.chat});
  final AuthStore auth;
  final FamilyStore store;

  /// المحادثات; without one the chat is off (tests that do not use it).
  final ChatStore? chat;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider.value(value: store),
        Provider.value(value: store.repo),
        if (chat != null) ChangeNotifierProvider.value(value: chat!) else ChangeNotifierProvider(create: (_) => ChatStore()),
      ],
      child: MaterialApp(
        title: 'نسب برعاص',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          // Arabic, with the dates in 0-9 like the rest of the app.
          LatinDigitsMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // On wide screens (web/desktop) keep a phone-width column on a deep
        // emerald backdrop, echoing the original prototype's device frame.
        builder: (context, child) => TouchTextEditing(child: UpdateGate(child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: NaskhTextScaler(MediaQuery.textScalerOf(context)),
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              if (c.maxWidth <= 600) return child!;
              return DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.topCenter,
                    radius: 1.4,
                    colors: [
                      Color(0xFF123B2C),
                      Color(0xFF061B14),
                      Color(0xFF04120D),
                    ],
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: child,
                    ),
                  ),
                ),
              );
            },
          ),
        ))),
        home: const AuthGate(signedIn: SessionScope(child: ChatSession(child: HomeShell()))),
      ),
    );
  }
}
