import 'package:flutter/material.dart';

import 'core/api/transport_api.dart';
import 'core/theme/app_theme.dart';
import 'screens/auth/login_page.dart';
import 'screens/home/home_shell.dart';

class TransportApp extends StatefulWidget {
  const TransportApp({super.key});

  @override
  State<TransportApp> createState() => _TransportAppState();
}

class _TransportAppState extends State<TransportApp> {
  final _api = TransportApi(apiBaseUrl);
  Map<String, dynamic>? _user;

  Future<void> _signIn(String email, String password) async {
    final response = await _api.login(email, password);
    _api.token = response['token'] as String;
    setState(() => _user = Map<String, dynamic>.from(response['user'] as Map));
  }

  void _signOut() {
    _api.token = null;
    setState(() => _user = null);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WTS wFleetline',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: canvas,
        colorScheme: ColorScheme.fromSeed(seedColor: ink, primary: ink),
        fontFamily: 'Roboto',
        appBarTheme: const AppBarTheme(
          backgroundColor: canvas,
          foregroundColor: ink,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          hintStyle: const TextStyle(color: muted),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFE5EAE3)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: ink, width: 1.4),
          ),
        ),
      ),
      home: _user == null
          ? LoginPage(onSignIn: _signIn)
          : HomeShell(api: _api, user: _user!, onSignOut: _signOut),
    );
  }
}
