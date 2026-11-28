import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'router.dart';
import 'theme/us_theme.dart';

/// Widget root aplikasi Us.
class UsApp extends ConsumerWidget {
  const UsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'Us — Private Couple Companion',
      debugShowCheckedModeBanner: false,
      theme: UsTheme.lightTheme,
      routerConfig: router,
    );
  }
}
