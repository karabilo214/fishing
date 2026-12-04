import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Missing facts stay in storage; their placeholder rows are not rendered.
bool hasDisplayValue(BuildContext context, String? value) {
  if (value == null || value.trim().isEmpty || value.trim() == '—') {
    return false;
  }
  final l = Localizations.of<AppLocalizations>(context, AppLocalizations);
  return l == null ||
      ![
        l.noData,
        l.waterbodyDataUnknown,
        l.waterbodyTravelUnknown,
        l.waterbodyWeatherUnknown,
      ].any(value.contains);
}

class AvailableText extends StatelessWidget {
  const new(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
    this.semanticsLabel,
  });
  final String? data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;
  final String? semanticsLabel;
  @override
  Widget build(BuildContext context) => hasDisplayValue(context, data)
      ? Text(
          data!,
          style: style,
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: overflow,
          softWrap: softWrap,
          semanticsLabel: semanticsLabel,
        )
      : const SizedBox.shrink();
}
