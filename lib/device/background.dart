// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One Android service for an already paired radio. The BLE layer remains the
/// sole owner of the device. iOS uses CoreBluetooth background notifications.
class RadioBackground {
  RadioBackground(this.onUnavailable);
  final VoidCallback onUnavailable;
  static const _channel = MethodChannel('rosa/radio_session');
  Timer? _lease;
  bool _running = false;
  int _generation = 0;

  void sync({required bool online, required bool foreground}) {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (!online) {
      stop();
    } else if (foreground && !_running) {
      _running = true;
      final id = ++_generation;
      unawaited(_start(id));
    }
  }

  Future<void> _start(int id) async {
    try {
      await _channel.invokeMethod<void>('start');
      if (id != _generation) return;
      _lease = Timer.periodic(const Duration(seconds: 15), (_) => _renew(id));
    } on MissingPluginException {
      // Host-side Flutter tests do not start Android components.
    } on PlatformException {
      if (id == _generation) onUnavailable();
    }
  }

  Future<void> _renew(int id) async {
    try {
      if (await _channel.invokeMethod<bool>('renew') == true) return;
    } on PlatformException {
      // Android can revoke foreground execution while the link is active.
    } on MissingPluginException {
      return;
    }
    if (id == _generation) {
      _lease?.cancel();
      onUnavailable();
    }
  }

  void stop() {
    if (!_running) return;
    ++_generation;
    _running = false;
    _lease?.cancel();
    _lease = null;
    unawaited(_stop());
  }

  Future<void> _stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException {
      // Engine teardown and the finite native lease also release the service.
    } on MissingPluginException {
      return;
    }
  }
}
