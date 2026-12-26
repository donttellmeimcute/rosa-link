// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum RosaTheme {
  light('Rosa claro', ThemeMode.light),
  dark('Oscuro', ThemeMode.dark),
  genderfluid('Genderfluid', ThemeMode.dark),
  system('Del sistema', ThemeMode.system);

  const RosaTheme(this.label, this.mode);
  final String label;
  final ThemeMode mode;

  // A single, separate local preference. Never include it in the radio
  // profile, a Bluetooth exchange or a network registration.
  static const _store = FlutterSecureStorage();
  static const _key = 'rosa.appearance.v1';

  static Future<RosaTheme> restore() async {
    try {
      final saved = await _store
          .read(key: _key)
          .timeout(const Duration(seconds: 1));
      for (final value in values) {
        if (value.name == saved) return value;
      }
    } catch (_) {
      // Theme storage must never prevent the app from starting.
    }
    return light;
  }

  Future<bool> remember() async {
    try {
      await _store.write(key: _key, value: name);
      return true;
    } catch (_) {
      return false;
    }
  }
}

class GenderfluidFlag extends StatelessWidget {
  const GenderfluidFlag({super.key});

  static const stripes = [
    Color(0xffff75a2),
    Color(0xffffffff),
    Color(0xffbe18d6),
    Color(0xff000000),
    Color(0xff333ebd),
  ];

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: const Color(0xff544e68)),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.all(1),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          width: 23,
          height: 15,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final color in stripes)
                Expanded(child: ColoredBox(color: color)),
            ],
          ),
        ),
      ),
    ),
  );
}
