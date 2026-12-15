import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:s_map/commons/blocs/blocs.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/services/voice_guidance_service.dart';

/// Headless widget lắng nghe [NavigationBloc] để phát thông báo giọng nói TTS tiếng Việt.
///
/// Tách rời lifecycle và logic TTS khỏi UI của HomeScreen.
class NavigationVoiceListener extends StatefulWidget {
  final Widget child;

  const NavigationVoiceListener({
    super.key,
    required this.child,
  });

  @override
  State<NavigationVoiceListener> createState() => _NavigationVoiceListenerState();
}

class _NavigationVoiceListenerState extends State<NavigationVoiceListener> {
  final VoiceGuidanceService _voiceGuidance = VoiceGuidanceService();
  NavigationState _previousNavState = const NavigationState();

  @override
  void initState() {
    super.initState();
    _voiceGuidance.init();
    try {
      final speedAlertEnabled =
          context.read<AppCubit>().state.speedAlertVoiceEnabled;
      _voiceGuidance.setSpeedAlertEnabled(speedAlertEnabled);
    } catch (_) {}
  }

  @override
  void dispose() {
    _voiceGuidance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<AppCubit, AppState>(
          listenWhen: (prev, curr) =>
              prev.speedAlertVoiceEnabled != curr.speedAlertVoiceEnabled,
          listener: (context, appState) {
            _voiceGuidance
                .setSpeedAlertEnabled(appState.speedAlertVoiceEnabled);
          },
        ),
        BlocListener<NavigationBloc, NavigationState>(
          listenWhen: (prev, curr) =>
              prev.status != curr.status ||
              prev.currentInstructionIndex != curr.currentInstructionIndex ||
              prev.isPreAnnounced != curr.isPreAnnounced ||
              prev.currentSpeedKmh != curr.currentSpeedKmh ||
              prev.distanceToNextInstruction !=
                  curr.distanceToNextInstruction ||
              prev.routeHazards != curr.routeHazards,
          listener: (context, navState) {
            final prev = _previousNavState;
            _voiceGuidance.onNavigationStateChanged(prev, navState);
            _previousNavState = navState;
          },
        ),
      ],
      child: widget.child,
    );
  }
}
