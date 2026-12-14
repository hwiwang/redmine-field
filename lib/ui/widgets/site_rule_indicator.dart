import 'package:material_ui/material_ui.dart';
import '../../l10n/app_localizations.dart';

class SiteRuleIndicatorIcon extends StatelessWidget {
  final String? tooltip;

  const SiteRuleIndicatorIcon({super.key, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Tooltip(
      message: tooltip ?? s.siteScriptRuleRestrictedTooltip,
      triggerMode: TooltipTriggerMode.tap,
      preferBelow: false,
      showDuration: const Duration(seconds: 2),
      child: const Padding(
        padding: EdgeInsets.all(4),
        child: Icon(
          Icons.info_outline,
          size: 16,
          color: Color(0xFF64748B),
        ),
      ),
    );
  }
}
