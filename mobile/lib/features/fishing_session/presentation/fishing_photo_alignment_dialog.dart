import 'package:fishtactix/features/fishing_session/domain/fishing_photo_alignment.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_photo_projection.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class FishingPhotoAlignmentDialog extends StatefulWidget {
  const new({
    required this.point,
    required this.previous,
    required this.suggestHeading,
    super.key,
  });

  final GridPoint? point;
  final FishingPhotoAlignment? previous;
  final Future<double?> Function(GridPoint) suggestHeading;

  @override
  State<FishingPhotoAlignmentDialog> createState() =>
      _FishingPhotoAlignmentDialogState();
}

class _FishingPhotoAlignmentDialogState
    extends State<FishingPhotoAlignmentDialog> {
  final form = GlobalKey<FormState>();
  late final TextEditingController latitude = _controller(
    widget.previous?.point.latitude ?? widget.point?.latitude,
  );
  late final TextEditingController longitude = _controller(
    widget.previous?.point.longitude ?? widget.point?.longitude,
  );
  late final TextEditingController heading = _controller(
    widget.previous?.heading,
  );
  late final TextEditingController tilt = _controller(
    widget.previous?.tilt ?? FishingPhotoAlignment.defaultTilt,
  );
  late final TextEditingController fieldOfView = _controller(
    widget.previous?.fieldOfView ?? FishingPhotoAlignment.defaultFieldOfView,
  );
  late final TextEditingController height = _controller(
    widget.previous?.height ?? FishingPhotoProjection.standingBankHeightM,
  );
  String? headingError;
  bool working = false;

  static TextEditingController _controller(double? value) =>
      TextEditingController(text: value?.toString());

  static double? _number(String? text) =>
      double.tryParse(text?.trim().replaceAll(',', '.') ?? '');

  @override
  void dispose() {
    for (final controller in [
      latitude,
      longitude,
      heading,
      tilt,
      fieldOfView,
      height,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (working || !form.currentState!.validate()) return;
    final point = GridPoint(_number(latitude.text)!, _number(longitude.text)!);
    final down = _number(tilt.text)!;
    final fov = _number(fieldOfView.text)!;
    final heightM = _number(height.text)!;
    var direction = _number(heading.text);
    if (direction == null) {
      setState(() {
        working = true;
        headingError = null;
      });
      try {
        direction = await widget.suggestHeading(point);
      } on Exception {
        direction = null;
      }
      if (!mounted) return;
      setState(() => working = false);
      if (direction == null) {
        setState(() {
          headingError = AppLocalizations.of(context)
              .fishingAlignmentNeedHeading;
        });
        return;
      }
      heading.text = direction.toStringAsFixed(0);
    }
    Navigator.of(context).pop(
      FishingPhotoAlignment(
        point: point,
        heading: direction,
        tilt: down,
        fieldOfView: fov,
        height: heightM,
        visibleWater: widget.previous?.visibleWater ?? const [],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    Widget field(
      TextEditingController controller,
      String label,
      double min,
      double max, {
      bool optional = false,
      String? error,
    }) => TextFormField(
      controller: controller,
      enabled: !working,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      decoration: InputDecoration(labelText: label, errorText: error),
      onChanged: optional
          ? (_) {
              if (headingError != null) setState(() => headingError = null);
            }
          : null,
      validator: (text) {
        if (optional && (text?.trim().isEmpty ?? true)) return null;
        final value = _number(text);
        return value != null && value.isFinite && value >= min && value <= max
            ? null
            : l.fishingAlignmentInvalid;
      },
    );

    return AlertDialog(
      title: Text(l.fishingAlignmentTitle),
      content: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.fishingAlignmentHelp),
              field(
                latitude,
                l.fishingAlignmentLatitude,
                -89.999999,
                89.999999,
              ),
              field(longitude, l.fishingAlignmentLongitude, -180, 180),
              field(
                heading,
                l.fishingAlignmentHeading,
                0,
                360,
                optional: true,
                error: headingError,
              ),
              field(tilt, l.fishingAlignmentTilt, -30, 70),
              field(fieldOfView, l.fishingAlignmentFov, 20, 130),
              field(height, l.fishingAlignmentHeight, .5, 30),
              if (working) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.tackleCancel),
        ),
        FilledButton(
          onPressed: working ? null : save,
          child: Text(l.fishingDepths),
        ),
      ],
    );
  }
}
