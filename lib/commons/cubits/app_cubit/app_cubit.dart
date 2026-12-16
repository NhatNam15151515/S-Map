import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:s_map/commons/cubits/auth_cubit/auth_fallbacks.dart';
import 'package:s_map/commons/styles/styles.dart';
import 'package:s_map/commons/styles/themes/dark_theme.dart';
import 'package:s_map/commons/styles/themes/default_theme.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/localizations/app_localization.dart';
import 'package:s_map/routers/routers.dart';
import 'app_state.dart';

class AppCubit extends Cubit<AppState> with WidgetsBindingObserver {
  final ISharedPreferences _sharedPreferences;

  /// Global service resolvers set during app initialization
  static IPackageInfoService? defaultPackageInfoService;
  static IFirebaseMessagingService? defaultMessagingService;
  static ISharedPreferences? defaultSharedPreferences;

  AppCubit({
    String? appName,
    IPackageInfoService? packageInfoService,
    ISharedPreferences? sharedPreferences,
    ThemeMode initialThemeMode = ThemeMode.system,
  })  : _sharedPreferences = sharedPreferences ??
            defaultSharedPreferences ??
            NoOpSharedPreferences(),
        super(AppState(
          type: AppStateType.initial,
          appStyle: getInitialStyle(initialThemeMode),
          themeMode: initialThemeMode,
          appName: appName ??
              (packageInfoService ?? defaultPackageInfoService)?.appName ??
              'S-Map',
          supportedLocale: SupportedLocale.vi,
        )) {
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {}
    AppStyle.setResolver(
      (context) => BlocProvider.of<AppCubit>(context).state.appStyle,
    );
    _loadSpeedAlertPreference();
  }

  Future<void> _loadSpeedAlertPreference() async {
    try {
      final enabled = await _sharedPreferences.getSpeedAlertVoiceEnabled();
      final aiCameraEnabled =
          await _sharedPreferences.getAiSpeedSignCameraEnabled();
      if (!isClosed &&
          (enabled != state.speedAlertVoiceEnabled ||
              aiCameraEnabled != state.aiSpeedSignCameraEnabled)) {
        emit(
          state.copyWith(
            speedAlertVoiceEnabled: enabled,
            aiSpeedSignCameraEnabled: aiCameraEnabled,
          ),
        );
      }
    } catch (_) {}
  }

  void toggleSpeedAlertVoice(bool enabled) {
    emit(state.copyWith(speedAlertVoiceEnabled: enabled));
    _sharedPreferences.saveSpeedAlertVoiceEnabled(enabled);
  }

  void toggleAiSpeedSignCamera(bool enabled) {
    emit(state.copyWith(aiSpeedSignCameraEnabled: enabled));
    _sharedPreferences.saveAiSpeedSignCameraEnabled(enabled);
  }

  @override
  Future<void> close() {
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
    return super.close();
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    if (state.themeMode == ThemeMode.system) {
      _updateStyleForMode(ThemeMode.system);
    }
  }

  @override
  void emit(AppState state) {
    if (isClosed) return;
    super.emit(state);
  }

  static AppStyle getInitialStyle(ThemeMode mode) {
    if (mode == ThemeMode.dark) return DarkTheme.instance;
    if (mode == ThemeMode.light) return DefaultTheme.instance;
    try {
      final isPlatformDark = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
      return isPlatformDark ? DarkTheme.instance : DefaultTheme.instance;
    } catch (_) {
      return DefaultTheme.instance;
    }
  }

  void onChangeThemeMode(ThemeMode mode) {
    _updateStyleForMode(mode);
    _sharedPreferences.saveThemeMode(_themeModeToString(mode));
  }

  void _updateStyleForMode(ThemeMode mode) {
    AppStyle style;
    if (mode == ThemeMode.dark) {
      style = DarkTheme.instance;
    } else if (mode == ThemeMode.light) {
      style = DefaultTheme.instance;
    } else {
      try {
        final isPlatformDark = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
        style = isPlatformDark ? DarkTheme.instance : DefaultTheme.instance;
      } catch (_) {
        style = DefaultTheme.instance;
      }
    }
    emit(state.copyWith(
      themeMode: mode,
      appStyle: style,
    ));
  }

  void toggleDarkMode(bool isDark) {
    onChangeThemeMode(isDark ? ThemeMode.dark : ThemeMode.light);
  }

  static ThemeMode parseThemeMode(String modeStr) {
    switch (modeStr) {
      case 'dark':
        return ThemeMode.dark;
      case 'light':
        return ThemeMode.light;
      case 'system':
      default:
        return ThemeMode.system;
    }
  }

  static String _themeModeToString(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.light:
        return 'light';
      case ThemeMode.system:
        return 'system';
    }
  }

  void onChangeLocale(SupportedLocale supportedLocale,
      [BuildContext? context]) {
    emit(state.copyWith(supportedLocale: supportedLocale));
    if (context != null) {
      context.setLocale(supportedLocale.locale);
    } else {
      try {
        final ctx = Routes.instance.rootNavigatorKey.currentContext;
        if (ctx != null) {
          ctx.setLocale(supportedLocale.locale);
        }
      } catch (_) {}
    }
  }

  Future<void> initMetaData() async {
    await Routes.instance.showMaintenanceAppDialog();
  }

  void onMainScreenMounted({IFirebaseMessagingService? messagingService}) {
    final service = messagingService ?? defaultMessagingService;
    if (service != null) {
      if (!service.fmsCompleter.isCompleted) {
        service.fmsCompleter.complete(true);
      }
      service.onAppStartedWithNotification();
    }
  }
}
