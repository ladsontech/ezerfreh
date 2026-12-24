import 'dart:async';
import 'dart:ui';

import 'package:ezer_fresh/src/core/router/app_router.dart';
import 'package:ezer_fresh/src/core/services/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ezer_fresh/firebase_options.dart';
import 'package:google_fonts/google_fonts.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final fonts = loadFonts();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
  } catch (e) {
    debugPrint('Firebase init error: $e');
  }

  await fonts;

  runApp(const ProviderScope(child: MyApp()));

  // Set up push notifications after the app is on screen. This can wait on a
  // permission prompt and the network, which used to hold up the first frame.
  unawaited(
    NotificationService().initialize().catchError((Object e) {
      debugPrint('Notification init error: $e');
    }),
  );
}

/// Loads the bundled fonts up front, so text doesn't change shape after it
/// appears. Capped, because showing the app matters more than its font.
Future<void> loadFonts() async {
  try {
    await GoogleFonts.pendingFonts([
      for (final weight in [FontWeight.w400, FontWeight.w700, FontWeight.w900])
        GoogleFonts.lato(fontWeight: weight),
      for (final weight in [
        FontWeight.w500,
        FontWeight.w600,
        FontWeight.w700,
        FontWeight.w800,
      ])
        GoogleFonts.plusJakartaSans(fontWeight: weight),
    ]).timeout(const Duration(seconds: 2));
  } catch (e) {
    debugPrint('Fonts not ready: $e');
  }
}

/// Lets a mouse drag banners and category rows, as touch already can.
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;

    final lightTheme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
      textTheme: GoogleFonts.latoTextTheme(textTheme).copyWith(
        displayLarge: GoogleFonts.oswald(
          fontSize: 57,
          fontWeight: FontWeight.bold,
        ),
        titleLarge: GoogleFonts.lato(fontSize: 22, fontWeight: FontWeight.bold),
        bodyMedium: GoogleFonts.lato(fontSize: 14),
        bodySmall: GoogleFonts.lato(fontSize: 12),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: GoogleFonts.lato(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: Colors.black87,
        ),
        iconTheme: const IconThemeData(color: Colors.black87),
      ),
      cardTheme: CardThemeData(
        elevation: 2.0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16.0),
        ),
      ),
    );

    final appRouter = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'Ezer Fresh',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: notificationMessengerKey,
      theme: lightTheme,
      scrollBehavior: const _AppScrollBehavior(),
      routerConfig: appRouter,
    );
  }
}
