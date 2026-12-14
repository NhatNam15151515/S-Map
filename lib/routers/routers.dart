import 'dart:async';
import 'dart:io';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/enums/enums.dart';
import 'package:s_map/commons/utils/utils.dart';
import 'package:s_map/commons/widgets/widgets.dart';
import 'package:s_map/constants/constants.dart';
import 'package:s_map/screens/auth/login_screen.dart';
import 'package:s_map/screens/initial/initial_screen.dart';
import 'package:s_map/screens/onboarding/onboarding_screen.dart';
import 'package:s_map/screens/main/user/full_image.dart';
import 'package:s_map/screens/main/home/home_screen.dart';
import 'package:s_map/screens/main/main_screen.dart';
import 'package:s_map/screens/main/saved/saved_screen.dart';
import 'package:s_map/screens/main/user/user_screen.dart';
import 'package:s_map/screens/search/search_screen.dart';
import 'package:s_map/screens/navigation/navigation_screen.dart';
import 'package:s_map/models/models.dart';
import 'package:s_map/screens/stats/stats_screen.dart';
import 'package:s_map/screens/stats/trip_detail_screen.dart';
import 'package:s_map/screens/settings/settings_screen.dart';
import 'package:s_map/screens/settings/offline_regions/offline_regions_screen.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:s_map/generated/locale_keys.g.dart';
import 'package:s_map/services/services.dart';
import 'package:s_map/flavor/flavor.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';
import 'app_routes.dart';

export 'app_routes.dart';

class Routes extends NavigatorObserver {
  static Routes instance = Routes();
  Completer<bool> routeMounted = Completer();

  final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey();

  BuildContext get context => rootNavigatorKey.currentContext!;

  late final GoRouter router;

  void popUntil(String routeName) {
    Routes.instance.rootNavigatorKey.currentState?.popUntil((route) =>
        route.settings.name ==
        (routeName.startsWith("/") ? routeName : "/$routeName"));
  }

  void popUntilFirst() {
    Routes.instance.rootNavigatorKey.currentState
        ?.popUntil((route) => route.isFirst);
  }

  Routes() {
    FirebaseMessagingService.loadingOverlayHandler = showLoadingDepend;
    router = GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: AppRoutes.initial,
      errorBuilder: (context, state) {
        return const SizedBox();
      },
      routes: <RouteBase>[
        GoRoute(
          path: AppRoutes.initial,
          builder: (context, state) => const InitialScreen(),
        ),
        GoRoute(
          path: AppRoutes.login,
          builder: (context, state) => const LoginScreen(),
        ),
        GoRoute(
          path: AppRoutes.onboarding,
          builder: (context, state) => const OnboardingScreen(),
        ),
        GoRoute(
          path: AppRoutes.search,
          builder: (context, state) {
            final extra = state.extra;
            LatLng? userLocation;
            bool? hasExistingDestinations;
            String? initialQuery;

            if (extra is SearchScreenArgs) {
              userLocation = extra.userLocation;
              hasExistingDestinations = extra.hasExistingDestinations;
              initialQuery = extra.initialQuery;
            } else if (extra is LatLng) {
              userLocation = extra;
            }
            return SearchScreen(
              userLocation: userLocation,
              hasExistingDestinations: hasExistingDestinations ?? false,
              initialQuery: initialQuery,
            );
          },
        ),
        GoRoute(
          path: AppRoutes.navigation,
          builder: (context, state) => const NavigationScreen(),
        ),
        GoRoute(
          path: AppRoutes.routeDrawing,
          builder: (context, state) {
            final payload = state.extra is RouteDrawingPayload
                ? state.extra as RouteDrawingPayload
                : null;
            return HomeScreen(initialRoutePayload: payload);
          },
        ),
        GoRoute(
          path: AppRoutes.tripDetail,
          builder: (context, state) {
            final trip = state.extra;
            if (trip is! TripRecordModel) {
              return Scaffold(
                body: Center(
                  child: Text(tr(LocaleKeys.stats_dashboard_invalid_trip_data)),
                ),
              );
            }
            return TripDetailScreen(trip: trip);
          },
        ),
        GoRoute(
          path: AppRoutes.settings,
          builder: (context, state) => const SettingsScreen(),
        ),
        GoRoute(
          path: AppRoutes.offlineRegions,
          builder: (context, state) => const OfflineRegionsScreen(),
        ),
        GoRoute(
          path: AppRoutes.fullImage,
          builder: (context, state) =>
              FullImageScreen(args: state.extra as AppImage),
        ),
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) {
            return MainScreen(navigationShell);
          },
          branches: [
            StatefulShellBranch(
              routes: <RouteBase>[
                GoRoute(
                  path: AppRoutes.home,
                  builder: (context, state) => HomeScreen(
                    initialRoutePayload: state.extra is RouteDrawingPayload
                        ? state.extra as RouteDrawingPayload
                        : null,
                  ),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: AppRoutes.saved,
                  builder: (context, state) => const SavedScreen(),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: <RouteBase>[
                GoRoute(
                  path: AppRoutes.stats,
                  builder: (context, state) => const StatsScreen(),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: <RouteBase>[
                GoRoute(
                  path: AppRoutes.user,
                  builder: (context, state) => const UserScreen(),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  StreamSubscription<AuthState>? _authSubscription;

  void applyWithAuthState(AuthCubit authCubit) {
    _authSubscription?.cancel();
    AuthStateType? lastNavigatedType;

    void handleState(AuthState event) async {
      await routeMounted.future;
      final currentState = authCubit.state;
      if (currentState.type != event.type) return;
      // Chỉ điều hướng khi trạng thái Auth thực sự thay đổi loại (tránh đá user
      // về HomeScreen khi profile được cập nhật nền lúc đang ở Settings/Navigation).
      if (lastNavigatedType == currentState.type) return;

      final ctx = rootNavigatorKey.currentContext;
      if (ctx == null || !ctx.mounted) return;

      lastNavigatedType = currentState.type;
      switch (currentState.type) {
        case AuthStateType.unAuthenticated:
          ctx.go(AppRoutes.login);
          break;
        case AuthStateType.onboarding:
          ctx.go(AppRoutes.onboarding);
          break;
        case AuthStateType.authenticated:
          ctx.go(AppRoutes.home);
          break;
        default:
          break;
      }
    }

    if (!authCubit.state.isInitial) {
      handleState(authCubit.state);
    }
    _authSubscription = authCubit.stream.listen(handleState);
  }

  OverlayState? get _appOverlayState => rootNavigatorKey.currentState?.overlay;

  OverlayEntry showLoadingOverlay() {
    OverlayEntry overlayEntry = OverlayEntry(builder: (context) {
      final colorScheme = Theme.of(context).colorScheme;
      return Container(
        color: colorScheme.shadow.withValues(alpha: 0.2),
        alignment: Alignment.center,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: colorScheme.shadow.withValues(alpha: 0.12),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Shimmer.fromColors(
            baseColor: colorScheme.primary,
            highlightColor: colorScheme.primary.withValues(alpha: 0.4),
            child: AppAsset.logoOf(context).image.build(
              size: const Size(40, 40),
            ),
          ),
        ),
      );
    });

    _appOverlayState?.insert(overlayEntry);
    return overlayEntry;
  }

  Future<void> showLoadingDepend(Future future) async {
    final overlay = showLoadingOverlay();

    try {
      await future;
    } catch (e) {
      debugPrint(e.toString());
    }
    if (overlay.mounted) {
      overlay.remove();
    }
  }

  Future<void> showMaintenanceAppDialog() async {
    final res = RemoteConfigService().maintenance;
    if (!res) return;

    final Completer<void> removeUpdateOverlayCompleter = Completer<void>();
    OverlayEntry overlayEntry = OverlayEntry(builder: (context) {
      return MaintenancePopup(
        removeUpdateOverlayCompleter: removeUpdateOverlayCompleter,
      );
    });
    final overlayState = _appOverlayState;
    if (overlayState == null) return;
    overlayState.insert(overlayEntry);
    await removeUpdateOverlayCompleter.future;
    if (overlayEntry.mounted) {
      overlayEntry.remove();
    }
  }

  Future<void> showUpdateAppDialog() async {
    final res = await RemoteConfigService().mustUpdate();
    if (!res) return;

    final Completer<void> removeUpdateOverlayCompleter = Completer<void>();
    OverlayEntry overlayEntry = OverlayEntry(builder: (context) {
      return UpdatePopup(
        onCancel: () {
          if (!removeUpdateOverlayCompleter.isCompleted) {
            removeUpdateOverlayCompleter.complete();
          }
        },
        onConfirm: () {
          if (!removeUpdateOverlayCompleter.isCompleted) {
            removeUpdateOverlayCompleter.complete();
          }
          final isAndroid = Platform.isAndroid;
          final appId = isAndroid
              ? Flavor.instance.bundleId
              : Flavor.instance.iosAppId;
          final storeUrl = Uri.parse(
            isAndroid
                ? 'https://play.google.com/store/apps/details?id=$appId'
                : 'https://apps.apple.com/app/id$appId',
          );
          launchUrl(storeUrl, mode: LaunchMode.externalApplication);
        },
      );
    });
    final overlayState = _appOverlayState;
    if (overlayState == null) return;
    overlayState.insert(overlayEntry);
    await removeUpdateOverlayCompleter.future;
    if (overlayEntry.mounted) {
      overlayEntry.remove();
    }
  }
}
