import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'core/config/app_backend_config.dart';
import 'features/auth/data/auth_and_couple_repository.dart';
import 'features/location/presentation/in_app_street_view_screen.dart';
import 'features/moments/data/moments_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  InAppStreetViewScreen.ensurePlatformRegistered();

  final prefs = await SharedPreferences.getInstance();
  final backendConfig = await AppBackendConfig.initialize();
  await LocalReminderService.initialize();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appBackendConfigProvider.overrideWithValue(backendConfig),
      ],
      child: const UsApp(),
    ),
  );
}
