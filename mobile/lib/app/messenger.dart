import 'package:material_ui/material_ui.dart';

/// App-wide messenger: lets flows show a message even after the route changes.
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

void showMessage(String text) {
  rootMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
