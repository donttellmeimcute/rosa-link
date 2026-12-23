// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

class Peer {
  const Peer(this.id, this.name, this.signal);
  final String id, name;
  final int? signal;
  String get shortId => id.substring(max(0, id.length - 5)).toUpperCase();
}

abstract interface class RadioPipe {
  Stream<Uint8List> get input;
  Stream<void> get loss;
  Future<void> write(Uint8List data);
  Future<void> close();
}

class RadioBle implements RadioPipe {
  static String fullUuid(String name) {
    final s = name.toLowerCase();
    return s.length == 4 ? '0000$s-0000-1000-8000-00805f9b34fb' : s;
  }

  static bool recognized(String name, Iterable<String> services) {
    return RegExp(
          r'^(RT[- _]?950|RADTEL|ROSA LINK|WALKIE[- ]?TALKIE)',
          caseSensitive: false,
        ).hasMatch(name) ||
        services.any(
          (s) => const [
            'ff30',
            'ffe0',
            'ff32',
            'ffe1',
          ].any((part) => fullUuid(s) == fullUuid(part)),
        );
  }

  late String service, characteristic;
  final _lost = StreamController<void>.broadcast();
  final _in = StreamController<Uint8List>.broadcast();
  @override
  Stream<Uint8List> get input => _in.stream;
  @override
  Stream<void> get loss => _lost.stream;
  StreamSubscription<Uint8List>? _rx;
  StreamSubscription<bool>? _link;
  String? _id;
  bool _ready = false, _withoutResponse = false, _closed = false;
  Future<void> _line = Future.value();

  static Future<void> scan(
    void Function(Peer) found, {
    Duration duration = const Duration(seconds: 9),
    Future<void>? cancel,
  }) async {
    await UniversalBle.requestPermissions();
    final state = await UniversalBle.getBluetoothAvailabilityState();
    if (state != AvailabilityState.poweredOn) {
      throw const FormatException(
        'Activa Bluetooth y permite el acceso en los ajustes del teléfono',
      );
    }
    final sub = UniversalBle.scanStream.listen((d) {
      final name = (d.name ?? '').trim();
      if (!recognized(name, d.services)) return;
      found(
        Peer(d.deviceId, name.isEmpty ? 'Equipo sin nombre' : name, d.rssi),
      );
    });
    try {
      await UniversalBle.startScan();
      await Future.any([Future<void>.delayed(duration), ?cancel]);
    } finally {
      await sub.cancel();
      await UniversalBle.stopScan();
    }
  }

  Future<void> open(String id) async {
    if (_closed || _id != null) throw StateError('Conexión Bluetooth en uso');
    _id = id;
    try {
      await UniversalBle.stopScan();
      await UniversalBle.connect(id, timeout: const Duration(seconds: 12));
      if (_closed) throw StateError('Cancelado');
      _link = UniversalBle.connectionStream(id).listen((connected) {
        if (!connected && !_closed) {
          _ready = false;
          _lost.add(null);
        }
      });
      final services = await UniversalBle.discoverServices(id);
      // Subscribe to just one bidirectional data characteristic. Never write
      // to the module configuration, name, pairing or baud-rate interfaces.
      final candidates = [
        for (final part in ['ff32', 'ffe1'])
          for (final s in services)
            for (final ch in s.characteristics)
              if (fullUuid(ch.uuid) == fullUuid(part) &&
                  ch.properties.contains(CharacteristicProperty.notify) &&
                  (ch.properties.contains(
                        CharacteristicProperty.writeWithoutResponse,
                      ) ||
                      ch.properties.contains(CharacteristicProperty.write)))
                (s.uuid, ch),
      ];
      final port = candidates.firstOrNull?.$2;
      if (port == null ||
          !port.properties.contains(CharacteristicProperty.notify)) {
        throw const FormatException(
          'El dispositivo no ofrece el puerto de datos de Rosa',
        );
      }
      service = candidates.first.$1;
      characteristic = port.uuid;
      _withoutResponse = port.properties.contains(
        CharacteristicProperty.writeWithoutResponse,
      );
      if (!_withoutResponse &&
          !port.properties.contains(CharacteristicProperty.write)) {
        throw const FormatException('El puerto no acepta datos');
      }
      if (_closed) throw StateError('Cancelado');
      _rx =
          UniversalBle.characteristicValueStream(
            id,
            characteristic,
            serviceId: service,
          ).listen(
            (bytes) {
              if (!_closed) _in.add(bytes);
            },
            onError: (Object _) {
              if (!_closed) _lost.add(null);
            },
          );
      await UniversalBle.subscribeNotifications(id, service, characteristic);
      if (_closed) throw StateError('Cancelado');
      _ready = true;
    } catch (_) {
      await close();
      rethrow;
    }
  }

  @override
  Future<void> write(Uint8List data) {
    final result = _line.then((_) async {
      for (int offset = 0; offset < data.length; offset += 20) {
        if (!_ready || _closed) throw StateError('Bluetooth desconectado');
        final end = min(data.length, offset + 20);
        final timer = Stopwatch()..start();
        await UniversalBle.write(
          _id!,
          service,
          characteristic,
          Uint8List.sublistView(data, offset, end),
          withoutResponse: _withoutResponse,
          timeout: const Duration(seconds: 2),
        );
        // 8N1 at 9600 baud. Do not overrun the module even at larger ATT MTUs.
        final remaining =
            (end - offset) * 1050 + 1200 - timer.elapsedMicroseconds;
        if (remaining > 0) {
          await Future<void>.delayed(Duration(microseconds: remaining));
        }
      }
    });
    _line = result.catchError((Object _) {});
    return result;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _ready = false;
    final id = _id;
    await _rx?.cancel();
    await _link?.cancel();
    if (id != null) {
      try {
        await UniversalBle.disconnect(id);
      } catch (_) {}
    }
    _id = null;
    await _lost.close();
    await _in.close();
  }
}
