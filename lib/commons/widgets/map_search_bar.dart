import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:s_map/commons/styles/styles.dart';
import 'package:s_map/generated/locale_keys.g.dart';
import 'package:s_map/models/models.dart';

class MapSearchBar extends StatelessWidget {
  final bool showBackButton;
  final VoidCallback? onBackPressed;
  final ValueChanged<PoiModel>? onPoiSelected;
  final VoidCallback? onTap;
  final String? activeSearchText;
  final VoidCallback? onClearSearch;
  final VoidCallback? onVoicePressed;
  final Widget? trailing;

  const MapSearchBar({
    super.key,
    this.showBackButton = false,
    this.onBackPressed,
    this.onPoiSelected,
    this.onTap,
    this.activeSearchText,
    this.onClearSearch,
    this.onVoicePressed,
    this.trailing,
  });

  bool get _hasActiveSearch =>
      activeSearchText != null && activeSearchText!.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Semantics(
      label: tr(LocaleKeys.search_bar_title),
      button: true,
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: colorScheme.outline.withAlpha(50),
            width: 0.5,
          ),
          boxShadow: [
            BoxShadow(
              color: colorScheme.shadow.withValues(alpha: 0.12),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: colorScheme.shadow.withValues(alpha: 0.04),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(28),
          child: InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  if (showBackButton)
                    IconButton(
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: colorScheme.onSurface,
                        size: 22,
                      ),
                      onPressed: onBackPressed,
                      tooltip: tr(LocaleKeys.common_back),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Icon(
                        Icons.location_on_rounded,
                        color: colorScheme.primary,
                        size: 24,
                      ),
                    ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      _hasActiveSearch
                          ? activeSearchText!
                          : tr(LocaleKeys.search_bar_placeholder),
                      style: _hasActiveSearch
                          ? colorScheme.onSurface.textTheme.textStyle.copyWith(
                              fontSize: 15,
                              fontWeight: AppFontWeight.medium.weight,
                            )
                          : colorScheme.onSurfaceVariant.textTheme.textStyle
                              .copyWith(
                              fontSize: 15,
                              fontWeight: AppFontWeight.regular.weight,
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_hasActiveSearch)
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        color: colorScheme.onSurface,
                        size: 20,
                      ),
                      onPressed: onClearSearch,
                      tooltip: tr(LocaleKeys.cancel),
                      padding: const EdgeInsets.all(8),
                      constraints: const BoxConstraints(),
                    )
                  else
                    IconButton(
                      icon: Icon(
                        Icons.mic_none_rounded,
                        color: colorScheme.onSurface,
                        size: 22,
                      ),
                      onPressed: onVoicePressed ?? () {},
                      tooltip: tr(LocaleKeys.search_bar_voice),
                      padding: const EdgeInsets.all(8),
                      constraints: const BoxConstraints(),
                    ),
                  const SizedBox(width: 4),
                  if (trailing != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: trailing!,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
