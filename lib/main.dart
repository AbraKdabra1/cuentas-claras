import 'package:flutter/material.dart';

import 'core/app_info.dart';

void main() {
  runApp(const CuentasClarasApp());
}

class CuentasClarasApp extends StatelessWidget {
  const CuentasClarasApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF0F766E)),
      home: const Scaffold(body: Center(child: Text(kAppName))),
    );
  }
}
