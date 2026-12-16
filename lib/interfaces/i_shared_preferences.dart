/// Interface for lightweight, non-sensitive local key-value storage.
///
/// Concrete implementation: [AppSharedPreferences] in services/flutter_secure.dart.
/// Declared here so [commons_logic] layer (cubits, mixins) can depend on the
/// abstraction instead of the concrete service.
abstract class ISharedPreferences {
  /// Returns true if this is the first time the app has been installed
  /// (used to clear secure storage on fresh installs).
  Future<bool> get1stInstall();

  /// Marks the first-install flag as consumed so it won't trigger again.
  Future<void> save1stInstall();

  /// Gets stored theme mode preference ('system', 'light', 'dark').
  Future<String?> getThemeMode();

  /// Saves theme mode preference ('system', 'light', 'dark').
  Future<void> saveThemeMode(String mode);

  /// Returns true if the user has completed the initial onboarding flow.
  Future<bool> getOnboardingCompleted();

  /// Saves the onboarding completed status.
  Future<void> saveOnboardingCompleted(bool value);

  /// Returns true if voice speed-limit reminders & over-speed warnings are enabled.
  Future<bool> getSpeedAlertVoiceEnabled();

  /// Saves whether voice speed-limit alerts are enabled.
  Future<void> saveSpeedAlertVoiceEnabled(bool value);

  /// Returns true if offline AI camera speed-sign detection fallback is enabled (default: false).
  Future<bool> getAiSpeedSignCameraEnabled();

  /// Saves whether offline AI camera speed-sign detection fallback is enabled.
  Future<void> saveAiSpeedSignCameraEnabled(bool value);
}
