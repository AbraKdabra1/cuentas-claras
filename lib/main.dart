import 'package:flutter/material.dart';

import 'app.dart';
import 'data/repository.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = await Repository.open();
  final state = AppState(repo);
  await state.init();
  runApp(CuentasClarasApp(state: state));
}
