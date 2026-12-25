import 'package:flutter/material.dart';

import 'app.dart';
import 'core/resource/bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final initialRoute = await bootstrapApp();
  runApp(SiniGanApp(initialRoute: initialRoute));
}
