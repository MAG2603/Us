import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/utils/formatters.dart';
import '../features/auth/data/auth_and_couple_repository.dart';
import '../features/auth/presentation/auth_screen.dart';
import '../features/couple/data/couple_status_service.dart';
import '../features/couple/presentation/couple_pairing_screen.dart';
import '../features/home/presentation/home_dashboard_screen.dart';
import '../features/location/data/location_repository.dart';
import '../features/location/domain/location_models.dart';
import '../features/location/presentation/location_screen.dart';
import '../features/moments/data/moments_repository.dart';
import '../features/moments/domain/important_date_model.dart';
import '../features/moments/presentation/moments_screen.dart';
import '../features/profile/presentation/profile_screen.dart';
import '../features/savings/data/savings_repository.dart';
import '../features/savings/domain/savings_transaction_model.dart';
import '../features/savings/presentation/savings_screen.dart';
import 'theme/us_colors.dart';

/// Shell utama dengan 5-Tab Bottom Navigation Bar persis sesuai desain Lovable UI v1:
/// (`Beranda`, `Peta`, `Kalender`, `Tabungan`, `Akun`) dengan indikator titik pink (`•`)
/// di atas tab aktif dan kotak ikon biru muda lembut (`#DBEAFE`).
class MainAppShell extends ConsumerStatefulWidget {
  const MainAppShell({super.key});

  @override
  ConsumerState<MainAppShell> createState() => _MainAppShellState();
}

class _MainAppShellState extends ConsumerState<MainAppShell>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  late final List<Widget> _pages;
  Set<String>? _seenTxIds;
  Set<String>? _seenDateIds;
  int? _lastSeenMoodMs;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pages = [
      HomeDashboardScreen(
        onNavigateTab: _selectTab,
      ),
      const LocationScreen(),
      const MomentsScreen(),
      const SavingsScreen(),
      const ProfileScreen(),
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final repo = ref.read(locationRepositoryProvider);
        repo.configureAdaptivePolicy(isForegroundMapOpen: _selectedIndex == 1);
        // Izin lokasi diurus otomatis saat aplikasi dibuka (tanpa atur manual).
        final isWidgetTest =
            WidgetsBinding.instance.runtimeType.toString().contains('Test');
        if (!isWidgetTest) {
          unawaited(repo.ensureLocationAccessAutomatically());
        }
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final isResumed = state == AppLifecycleState.resumed;
    final repo = ref.read(locationRepositoryProvider);
    repo.configureAdaptivePolicy(
      isForegroundMapOpen: isResumed && _selectedIndex == 1,
    );
    if (isResumed) {
      final user = ref.read(currentUserStreamProvider).value;
      final couple = ref.read(activeCoupleStreamProvider).value;
      final partnerUid =
          (user != null && couple != null) ? couple.partnerUidOf(user.uid) : null;
      unawaited(
        repo.onAppResumed(
          uid: user?.uid,
          coupleId: couple?.coupleId,
          partnerUid: partnerUid,
        ),
      );
    }
  }

  void _selectTab(int idx) {
    if (_selectedIndex == idx) return;
    setState(() => _selectedIndex = idx);
    final repo = ref.read(locationRepositoryProvider);
    repo.configureAdaptivePolicy(
      isForegroundMapOpen: idx == 1,
    );
    if (idx == 0 || idx == 1) {
      final user = ref.read(currentUserStreamProvider).value;
      final couple = ref.read(activeCoupleStreamProvider).value;
      final partnerUid =
          (user != null && couple != null) ? couple.partnerUidOf(user.uid) : null;
      unawaited(
        repo.onAppResumed(
          uid: user?.uid,
          coupleId: couple?.coupleId,
          partnerUid: partnerUid,
        ),
      );
    }
  }

  static const _tabs = <({
    String label,
    IconData icon,
    IconData selectedIcon,
  })>[
    (
      label: 'Beranda',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
    ),
    (
      label: 'Peta',
      icon: Icons.location_on_outlined,
      selectedIcon: Icons.location_on_rounded,
    ),
    (
      label: 'Kalender',
      icon: Icons.calendar_today_outlined,
      selectedIcon: Icons.calendar_today_rounded,
    ),
    (
      label: 'Tabungan',
      icon: Icons.savings_outlined,
      selectedIcon: Icons.savings_rounded,
    ),
    (
      label: 'Akun',
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // Listener Global: Mendeteksi notifikasi keluar/masuk geofence pasangan (Kost, Kampus, Rumah)
    ref.listen<AsyncValue<LocationSample?>>(partnerLocationStreamProvider, (prev, next) {
      final sample = next.value;
      final couple = ref.read(activeCoupleStreamProvider).value;
      final user = ref.read(currentUserStreamProvider).value;
      if (sample != null && couple != null && user != null) {
        final partnerUid = couple.partnerUidOf(user.uid);
        final partnerName = couple.partnerNameOf(user.uid);
        final places = ref.read(savedPlacesStreamProvider).value ?? const [];
        if (partnerUid != null && partnerName.isNotEmpty) {
          ref.read(locationRepositoryProvider).checkPartnerGeofenceTransition(
            partnerUid: partnerUid,
            partnerName: partnerName,
            sample: sample,
            places: places,
          );
        }
      }
    });

    ref.listen<AsyncValue<List<SavedPlace>>>(savedPlacesStreamProvider, (prev, next) {
      final places = next.value;
      final sample = ref.read(partnerLocationStreamProvider).value;
      final couple = ref.read(activeCoupleStreamProvider).value;
      final user = ref.read(currentUserStreamProvider).value;
      if (places != null && places.isNotEmpty && sample != null && couple != null && user != null) {
        final partnerUid = couple.partnerUidOf(user.uid);
        final partnerName = couple.partnerNameOf(user.uid);
        if (partnerUid != null && partnerName.isNotEmpty) {
          ref.read(locationRepositoryProvider).checkPartnerGeofenceTransition(
            partnerUid: partnerUid,
            partnerName: partnerName,
            sample: sample,
            places: places,
          );
        }
      }
    });

    // Listener Global: Notifikasi saat pasangan menabung atau mengambil tabungan
    ref.listen<AsyncValue<List<SavingsTransaction>>>(
      savingsTransactionsStreamProvider,
      (prev, next) {
        final items = next.value;
        final user = ref.read(currentUserStreamProvider).value;
        final couple = ref.read(activeCoupleStreamProvider).value;
        if (items == null || user == null || couple == null) return;

        final currentIds = items.map((e) => e.transactionId).toSet();
        if (_seenTxIds == null) {
          _seenTxIds = currentIds;
          return;
        }
        final newPartnerTxs = items.where(
          (tx) =>
              !_seenTxIds!.contains(tx.transactionId) &&
              tx.actorUid != user.uid,
        );
        for (final tx in newPartnerTxs) {
          final isDeposit = tx.type == SavingsTransactionType.deposit ||
              tx.type == SavingsTransactionType.adjustment;
          final actorName = tx.actorNameSnapshot.isNotEmpty
              ? tx.actorNameSnapshot
              : couple.partnerNameOf(user.uid);
          final amountStr = Formatters.formatIdr(tx.amountIdr);
          LocalReminderService.showPartnerActivityNotification(
            id: 4000 + (tx.transactionId.hashCode.abs() % 1000),
            title: isDeposit
                ? '💰 $actorName menabung $amountStr'
                : '💸 $actorName mengambil $amountStr',
            body: tx.note.isNotEmpty
                ? tx.note
                : 'Saldo tabungan bersama telah diperbarui.',
            subText: 'Us • Tabungan',
          );
        }
        _seenTxIds = currentIds;
      },
    );

    // Listener Global: Notifikasi saat pasangan mengirim sapaan "Kangen" atau status baru
    ref.listen<AsyncValue<CoupleMoodStatus?>>(
      partnerMoodStatusStreamProvider,
      (prev, next) {
        final mood = next.value;
        final user = ref.read(currentUserStreamProvider).value;
        final couple = ref.read(activeCoupleStreamProvider).value;
        if (mood == null || user == null || couple == null) return;

        final moodMs = mood.updatedAt.millisecondsSinceEpoch;
        if (_lastSeenMoodMs == null) {
          _lastSeenMoodMs = moodMs;
          return;
        }
        if (moodMs > _lastSeenMoodMs! && mood.uid != user.uid && mood.isFresh) {
          _lastSeenMoodMs = moodMs;
          final partnerName = mood.senderName.isNotEmpty
              ? mood.senderName
              : couple.partnerNameOf(user.uid);
          LocalReminderService.showPartnerActivityNotification(
            id: 5000 + (mood.uid.hashCode.abs() % 500),
            title: mood.isPoke
                ? '💕 $partnerName mengirim sapaan!'
                : '💬 Status baru dari $partnerName',
            body: mood.message,
            subText: 'Us • Sapaan',
          );
        }
      },
    );

    // Listener Global: Notifikasi saat pasangan menambah hari penting baru
    ref.listen<AsyncValue<List<ImportantDateItem>>>(
      importantDatesStreamProvider,
      (prev, next) {
        final dates = next.value;
        final user = ref.read(currentUserStreamProvider).value;
        final couple = ref.read(activeCoupleStreamProvider).value;
        if (dates == null || user == null || couple == null) return;

        final currentIds = dates.map((d) => d.dateId).toSet();
        if (_seenDateIds == null) {
          _seenDateIds = currentIds;
          return;
        }
        final newPartnerDates = dates.where(
          (d) =>
              !_seenDateIds!.contains(d.dateId) &&
              d.createdByUid != user.uid &&
              !d.isArchived,
        );
        for (final d in newPartnerDates) {
          final partnerName = couple.partnerNameOf(user.uid);
          LocalReminderService.showPartnerActivityNotification(
            id: 6000 + (d.dateId.hashCode.abs() % 1000),
            title: '📅 $partnerName menambah hari penting',
            body: '${d.title} • ${d.date}',
            subText: 'Us • Kalender',
          );
        }
        _seenDateIds = currentIds;
      },
    );

    return Scaffold(
      backgroundColor: UsColors.warmBackground,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: IndexedStack(
            index: _selectedIndex,
            children: List.generate(_pages.length, (idx) {
              return TickerMode(
                enabled: _selectedIndex == idx,
                child: _pages[idx],
              );
            }),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
              child: Container(
                height: 74,
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: UsColors.whiteSurface,
                  borderRadius: BorderRadius.circular(28),
                  border:
                      Border.all(color: const Color(0xFFF1F5F9), width: 1.0),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                      blurRadius: 22,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: List.generate(_tabs.length, (idx) {
                    final tab = _tabs[idx];
                    final isSelected = _selectedIndex == idx;

                    return Expanded(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => _selectTab(idx),
                          child: SizedBox(
                            height: double.infinity,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Indikator titik pink kecil di atas tab aktif seperti di Lovable
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: isSelected ? 5 : 0,
                                  height: isSelected ? 5 : 0,
                                  margin: const EdgeInsets.only(bottom: 3),
                                  decoration: const BoxDecoration(
                                    color: UsColors.primaryPink,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: 42,
                              height: 32,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? UsColors.primaryBlueLight
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Icon(
                                isSelected ? tab.selectedIcon : tab.icon,
                                size: 22,
                                color: isSelected
                                    ? UsColors.primaryBlue
                                    : UsColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              tab.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isSelected
                                    ? UsColors.primaryBlue
                                    : UsColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Halaman splash transisi saat sesi pengguna dan data pasangan sedang dimuat dari cache/server.
class AppSplashScreen extends StatelessWidget {
  const AppSplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: UsColors.warmBackground,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset(
              'assets/images/us_heart_mascot.png',
              height: 90,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: 24),
            const SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: UsColors.primaryPink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Notifier untuk memicu evaluasi ulang redirect GoRouter tanpa membuat ulang instance GoRouter.
class _RouterRefreshNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();

  ref.listen(currentUserStreamProvider, (_, __) => refreshNotifier.notify());
  ref.listen(activeCoupleStreamProvider, (_, __) => refreshNotifier.notify());

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final userAsync = ref.read(currentUserStreamProvider);
      final coupleAsync = ref.read(activeCoupleStreamProvider);
      final path = state.uri.path;

      // 1. Saat inisialisasi sesi login masih berjalan, tetap di /splash (jangan tendang ke /auth)
      if (userAsync.isLoading) {
        return path == '/splash' ? null : '/splash';
      }

      final user = userAsync.value;
      final isAuthenticated = user != null;

      // 2. Jika belum masuk / sesi kosong, arahkan ke login
      if (!isAuthenticated) {
        return path == '/auth' ? null : '/auth';
      }

      // 3. Pengguna sudah login. Jika pengguna memiliki activeCoupleId namun dokumen pasangan masih dimuat dari server,
      // tunggu sejenak di /splash (JANGAN langsung diarahkan ke /pairing karena akan memicu pemutusan hubungan palsu!)
      if (user.activeCoupleId != null && coupleAsync.isLoading) {
        return path == '/splash' ? null : '/splash';
      }

      final couple = coupleAsync.value;
      final isPaired =
          couple != null && couple.isActive && couple.memberUids.length == 2;

      // 4. Jika belum memiliki pasangan yang terhubung aktif, buka onboarding pairing
      if (!isPaired) {
        return path == '/pairing' ? null : '/pairing';
      }

      // 5. Sudah terhubung resmi: Jika masih di splash, auth, atau pairing, masuk ke Beranda utama
      if (path == '/splash' || path == '/auth' || path == '/pairing') {
        return '/';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const AppSplashScreen(),
      ),
      GoRoute(
        path: '/auth',
        builder: (context, state) => const AuthScreen(),
      ),
      GoRoute(
        path: '/pairing',
        builder: (context, state) => const CouplePairingScreen(),
      ),
      GoRoute(
        path: '/',
        builder: (context, state) => const MainAppShell(),
      ),
    ],
  );
});
