import 'package:material_ui/material_ui.dart';

/// Shown for the moment the local session is read (no network, AC-001).
class SplashScreen extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Image.asset('assets/branding/app_icon.png', width: 128),
      ),
    ),
  );
}
