import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/styles/themes/themes.dart';
import 'package:s_map/di/app_repos_provider.dart';
import 'package:s_map/generated/codegen_loader.g.dart';
import 'package:s_map/localizations/app_localization.dart';
import 'package:s_map/routers/routers.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:s_map/services/services.dart';

class MyApp extends StatefulWidget {
  final ThemeMode initialThemeMode;
  const MyApp({super.key, this.initialThemeMode = ThemeMode.system});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late AppCubit appCubit;
  late AuthCubit authCubit;
  late MapDisplayCubit mapDisplayCubit;
  late FavoritesCubit favoritesCubit;
  late SavedRoutesCubit savedRoutesCubit;
  late RoutePreviewCubit routePreviewCubit;
  late NavigationBloc navigationBloc;
  late SyncBloc syncBloc;

  @override
  void initState() {
    super.initState();
    appCubit = AppCubit(initialThemeMode: widget.initialThemeMode);
    authCubit = AuthCubit();
    mapDisplayCubit = MapDisplayCubit();
    favoritesCubit = FavoritesCubit();
    savedRoutesCubit = SavedRoutesCubit();
    routePreviewCubit = RoutePreviewCubit(
      routingRepository: AppReposProvider.instance.routingRepos,
    );
    navigationBloc = NavigationBloc(
      routingRepository: AppReposProvider.instance.routingRepos,
      tripRepository: AppReposProvider.instance.tripRepos,
      poiRepository: AppReposProvider.instance.poiRepos,
    );
    syncBloc = SyncBloc(
      authService: FirebaseAuthService.instance,
      authRepos: AppReposProvider.instance.authRepos,
      autoStartOnQueue: true,
    );
    Routes.instance.applyWithAuthState(authCubit);
    authCubit.onAppStarted();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        FlutterNativeSplash.remove();
      } catch (_) {}
    });

    // Fallback: đảm bảo Native Splash luôn được gỡ bỏ sau tối đa 2.5 giây
    Future.delayed(const Duration(milliseconds: 2500), () {
      try {
        FlutterNativeSplash.remove();
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    appCubit.close();
    authCubit.close();
    favoritesCubit.close();
    mapDisplayCubit.close();
    savedRoutesCubit.close();
    routePreviewCubit.close();
    navigationBloc.close();
    syncBloc.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: appCubit),
        BlocProvider.value(value: authCubit),
        BlocProvider.value(value: mapDisplayCubit),
        BlocProvider.value(value: favoritesCubit),
        BlocProvider.value(value: savedRoutesCubit),
        BlocProvider.value(value: routePreviewCubit),
        BlocProvider.value(value: navigationBloc),
        BlocProvider.value(value: syncBloc),
      ],
      child: BlocListener<AuthCubit, AuthState>(
        bloc: authCubit,
        listenWhen: (previous, current) =>
            current.hasSignedInAccount &&
            (!previous.hasSignedInAccount ||
                previous.loggedInProfile?.id != current.loggedInProfile?.id),
        listener: (context, state) {
          // Khi đăng nhập tài khoản thật (từ Guest/chưa đăng nhập hoặc khôi phục phiên),
          // tự động đồng bộ toàn bộ dữ liệu local (địa điểm đã lưu, lộ trình vẽ, lịch sử chuyến đi)
          // lên tài khoản Firestore.
          final userId = state.loggedInProfile?.id;
          favoritesCubit.loadFavorites();
          savedRoutesCubit.loadSavedRoutes();
          syncBloc.add(SyncStarted(userId: userId));
        },
        child: BlocBuilder<AppCubit, AppState>(
          bloc: appCubit,
          builder: (context, state) {
            return EasyLocalization(
              useOnlyLangCode: true,
              supportedLocales: SupportedLocale.values
                  .map((e) => e.locale)
                  .toList(),
              path: SupportedLocale.assetLanguage,
              fallbackLocale: SupportedLocale.vi.locale,
              saveLocale: true,
              useFallbackTranslations: true,
              assetLoader: const CodegenLoader(),
              child: ScreenUtilInit(
                designSize: const Size(428, 989),
                minTextAdapt: true,
                splitScreenMode: true,
                builder: (context, child) {
                  return MaterialApp.router(
                    localizationsDelegates: context.localizationDelegates,
                    supportedLocales: context.supportedLocales,
                    theme: DefaultTheme.instance.light,
                    darkTheme: DarkTheme.instance.dark,
                    themeMode: state.themeMode,
                    debugShowCheckedModeBanner: false,
                    locale: context.locale,
                    builder: (context, widget) {
                      final routeMounted = Routes.instance.routeMounted;
                      if (!routeMounted.isCompleted) {
                        routeMounted.complete(true);
                      }
                      return GestureDetector(
                        onTap: () {
                          WidgetsBinding.instance.focusManager.primaryFocus
                              ?.unfocus();
                        },
                        child: MediaQuery(
                          data: MediaQuery.of(context),
                          child: widget ?? const SizedBox(),
                        ),
                      );
                    },
                    routerConfig: Routes.instance.router,
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
