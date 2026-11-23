import 'package:flutter/material.dart';

import 'app.dart';
import 'data/auth_store.dart';
import 'data/mock_data_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await AuthStore.instance.loadSession();
    await MockDataStore.instance.load();
    if (AuthStore.instance.isAuthenticatedWithServer) {
      MockDataStore.instance.syncFromServer();
    }
  } catch (error) {
    debugPrint('Gagal memuat data lokal: $error');
  }

  runApp(const SiniGanApp());
}
