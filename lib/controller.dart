// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'device/ble.dart';
import 'dmr/bridge.dart';
import 'dmr/network.dart';
import 'radio/link.dart';
import 'radio/memory.dart';
import 'radio/protocol.dart';
import 'sstv/picture.dart';

enum RadioState { off, scanning, opening, confirming, ready }

String readable(Object e) {
  if (e is LinkError) return e.message;
  if (e is FormatException) return e.message;
  if (e is TimeoutException) {
    return 'Se agotó la espera. Comprueba la conexión con la Radtel.';
  }
  if (e is PlatformException && e.code.contains('denied')) {
    return 'Revisa los permisos de la aplicación en Ajustes.';
  }
  return 'No se pudo completar la acción. Comprueba Bluetooth y la pantalla de la radio.';
}

typedef OpenPipe = Future<RadioPipe> Function(String);
typedef Discover =
    Future<void> Function(void Function(Peer), {Future<void>? cancel});
Future<RadioPipe> _open(String id) async {
  final pipe = RadioBle();
  await pipe.open(id);
  return pipe;
}

/// A credential is scoped to one station, network, master, port and suffix.
/// It never travels over the serial connection to the transceiver.
class Vault {
  const Vault();
  static const _store = FlutterSecureStorage();
  Future<String?> read(RadioAccount a) => _store.read(key: a.secretKey);
  Future<void> save(RadioAccount a, String pwd) =>
      _store.write(key: a.secretKey, value: pwd);
  Future<void> forget(RadioAccount a) => _store.delete(key: a.secretKey);
}

class RadioController extends ChangeNotifier {
  RadioController({
    OpenPipe open = _open,
    Discover discover = RadioBle.scan,
    this.vault = const Vault(),
  }) : _openPipe = open,
       _scan = discover;
  final OpenPipe _openPipe;
  final Discover _scan;
  final Vault vault;

  final peers = <String, Peer>{};
  final channels = <int, Channel>{};
  RadioState state = RadioState.off;
  Snapshot? status;
  RadioLink? _link;
  String? message, networkMessage;
  String? get code => _link?.code;
  Peer? peer;
  bool searched = false,
      readingList = false,
      working = false,
      awaitingSave = false;
  int _epoch = 0, _netEpoch = 0, _listEpoch = 0;
  bool _disposed = false, _stopping = false, _openingAudio = false;
  Completer<void>? _cancelScan;
  Future<void>? _scanDone;
  bool get online => state == RadioState.ready && _link?.active == true;
  bool get live => online && phase == NetPhase.online && status?.linked == true;
  bool get networkBusy =>
      _stopping ||
      _openingAudio ||
      (![NetPhase.offline, NetPhase.failed].contains(phase));
  bool get imageBusy =>
      uploading ||
      status?.loading == true ||
      status?.sending == true ||
      status?.staged == true;
  bool get locked => !online || working || imageBusy || networkBusy;
  Channel? get current => channels[status?.memory];
  String? get linkName =>
      state == RadioState.ready ? status?.callsign : peer?.name;
  bool get editing => _link?.editing == true;
  double progress = 0;
  bool get uploading => _link?.transferring == true;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void clearMessage() {
    message = null;
    _notify();
  }

  void tell(String? text) {
    message = text;
    _notify();
  }

  Future<void> scan() async {
    if (state != RadioState.off || _disposed || _scanDone != null) return;
    final epoch = ++_epoch;
    final cancel = _cancelScan = Completer<void>();
    peers.clear();
    message = null;
    state = RadioState.scanning;
    searched = false;
    _notify();
    try {
      final done = _scan((p) {
        if (epoch == _epoch && !_disposed) {
          peers[p.id] = p;
          _notify();
        }
      }, cancel: cancel.future);
      _scanDone = done;
      await done;
    } catch (e) {
      if (epoch == _epoch) message = readable(e);
    } finally {
      _scanDone = null;
      if (epoch == _epoch) {
        state = RadioState.off;
        searched = true;
        _notify();
      }
    }
  }

  void stopScan() {
    final c = _cancelScan;
    if (c != null && !c.isCompleted) c.complete();
  }

  Future<void> connect(Peer candidate) async {
    if (_disposed ||
        (state != RadioState.off && state != RadioState.scanning)) {
      return;
    }
    final number = ++_epoch;
    peer = candidate;
    message = null;
    state = RadioState.opening;
    stopScan();
    _notify();
    RadioLink? link;
    try {
      final pending = _scanDone;
      if (pending != null) await pending;
      if (number != _epoch) return;
      final pipe = await _openPipe(candidate.id);
      if (number != _epoch) {
        await pipe.close();
        return;
      }
      link = RadioLink(pipe);
      _link = link;
      link.onLost = () {
        if (number == _epoch) {
          unawaited(
            disconnect(
              reason:
                  'Se perdió el enlace. Suelta el PTT y pulsa Back en la radio.',
            ),
          );
        }
      };
      link.onStatus = (s) {
        if (number != _epoch) return;
        status = s;
        _notify();
      };
      state = RadioState.confirming;
      _notify();
      final s = await link.handshake();
      if (number != _epoch) return;
      if (s.linked) await link.internet(false);
      state = RadioState.ready;
      _notify();
      unawaited(readChannels());
    } catch (e) {
      await link?.close();
      if (number == _epoch) await disconnect(reason: readable(e));
    }
  }

  void _stopReading() {
    ++_listEpoch;
    readingList = false;
  }

  Future<void> readChannels() async {
    final link = _link;
    if (link == null || locked || readingList) return;
    final id = ++_listEpoch;
    readingList = true;
    message = null;
    _notify();
    final seen = <int, Channel>{};
    try {
      int index = 1;
      while (index <= 990 && id == _listEpoch && !locked) {
        final c = await link.readChannel(index);
        if (id != _listEpoch || locked) return;
        if (c == null) break;
        seen[c.index] = c;
        channels[c.index] = c;
        index = c.index + 1;
        if (seen.length < 12 || seen.length % 10 == 0) _notify();
      }
      if (id == _listEpoch && !locked) {
        channels.removeWhere((key, _) => !seen.containsKey(key));
      }
    } catch (e) {
      if (id == _listEpoch) message = readable(e);
    } finally {
      if (id == _listEpoch) {
        readingList = false;
        _notify();
      }
    }
  }

  Future<T> _use<T>(Future<T> Function(RadioLink) task) async {
    final link = _link;
    if (locked || link == null) throw LinkError.code(4);
    final number = _epoch;
    _stopReading();
    working = true;
    message = null;
    _notify();
    try {
      final result = await task(link);
      if (number != _epoch) throw const LinkError('Se cerró la sesión');
      return result;
    } finally {
      if (number == _epoch) {
        working = false;
        awaitingSave = false;
        _notify();
      }
    }
  }

  Future<void> _report(Future<void> Function() task) async {
    final number = _epoch;
    try {
      await task();
    } catch (e) {
      if (number == _epoch) tell(readable(e));
    }
  }

  // Selecting a memory hides the previous VFO. Preserve both for the return trip.
  ({Snapshot source, Snapshot dial})? _beforePhoto;
  Snapshot? get photoSource => _beforePhoto?.source;
  bool get photoReady {
    final s = status;
    return online &&
        s != null &&
        s.mode == 0 &&
        s.rx == s.tx &&
        validPhotoHz(s.rx) &&
        (s.isVfo || current?.tx == s.rx);
  }

  static bool validPhotoHz(int hz) =>
      hz >= 144000000 && hz < 148000000 && hz % 10 == 0;

  Future<void> prepareFm(int hz) => _use((link) async {
    if (!validPhotoHz(hz)) {
      throw const FormatException(
        'Usa de 144.000 a 147.99999 MHz en pasos de 10 Hz.',
      );
    }
    final source = status!;
    final dial = source.isVfo ? source : await link.setVfo(source.vfo, 0);
    if (link != _link) return;
    if (!dial.isVfo || dial.vfo != source.vfo) {
      throw const LinkError('La Radtel no confirmó el VFO seleccionado.');
    }
    _beforePhoto ??= (source: source, dial: dial);
    if (dial.tx != dial.rx) {
      throw const LinkError(
        'Este VFO tiene desplazamiento. Usa un VFO sin desplazamiento o una memoria FM simplex.',
      );
    }
    final actual = await link.setVfo(source.vfo, hz, mode: 0);
    if (!actual.isVfo ||
        actual.vfo != source.vfo ||
        actual.rx != hz ||
        !photoReady) {
      throw const LinkError(
        'La radio no confirmó FM simplex a esa frecuencia.',
      );
    }
  });

  Future<void> restoreTuning() => _report(
    () => _use((link) async {
      final previous = _beforePhoto;
      if (previous == null) return;
      final dial = previous.dial, source = previous.source;
      if (status!.vfo != dial.vfo || !status!.isVfo) {
        throw const LinkError(
          'Cambió la sintonía. Selecciona el canal en Radio.',
        );
      }
      if (status!.rx != dial.rx || status!.mode != dial.mode) {
        final actual = await link.setVfo(dial.vfo, dial.rx, mode: dial.mode);
        if (!actual.isVfo ||
            actual.vfo != dial.vfo ||
            actual.rx != dial.rx ||
            actual.mode != dial.mode) {
          throw const LinkError('Comprueba la sintonía del VFO en Radio.');
        }
      }
      if (!source.isVfo &&
          (await link.select(source.memory)).memory != source.memory) {
        throw const LinkError('La radio no confirmó la memoria anterior.');
      }
      if (link == _link) _beforePhoto = null;
    }),
  );

  Future<void> select(int i) => _report(
    () => _use((link) async {
      await link.select(i);
      if (link == _link) _beforePhoto = null;
    }),
  );
  Future<void> tune(int vfo, int hz, {int? mode}) => _use((link) async {
    final tuned = await link.setVfo(vfo, hz, mode: mode);
    if (link == _link) _beforePhoto = null;
    if (tuned.vfo != vfo ||
        !tuned.isVfo ||
        (hz != 0 && tuned.rx != hz) ||
        (mode != null && mode != tuned.mode)) {
      throw const LinkError(
        'Comprueba la frecuencia y el modo que admite la radio',
      );
    }
  });
  Future<Sweep?> sweep(Snapshot source, int step) async {
    final link = _link;
    if (link == null ||
        !online ||
        (step != 0 &&
            (locked || source.rx != status?.rx || source.vfo != status?.vfo))) {
      throw const LinkError('Cambió la sintonía o se cerró la sesión');
    }
    final result = await link.sweep(source.rx, step);
    if (_link != link) throw const LinkError('Se cerró la sesión');
    return result;
  }

  Future<Memory> load(int n) => _use((link) => link.readMemory(n));
  Future<Memory> save(Memory original, Memory next) => _use((link) async {
    final checked = await link.commit(
      original,
      next,
      proposed: () {
        if (link == _link) {
          awaitingSave = true;
          _notify();
        }
      },
    );
    if (link == _link) {
      channels[checked.index] = Channel(
        index: checked.index,
        rx: checked.rx,
        tx: checked.rxOnly ? 0 : checked.tx,
        mode: checked.mode,
        power: checked.power,
        name: checked.name,
      );
    }
    return checked;
  });
  void cancelEdit() => _link?.cancelEdit();
  Future<void> upload(AirPicture photo) => _report(
    () => _use((link) async {
      final selected = status!;
      final actual = await link.refresh();
      if (!photoReady ||
          selected.vfo != actual.vfo ||
          selected.memory != actual.memory ||
          selected.rx != actual.rx) {
        throw const LinkError(
          'Verifica la sintonía FM simplex antes de cargar la foto.',
        );
      }
      progress = 0;
      try {
        await link.upload(photo.mode.index, photo.payload, (n) {
          if (link == _link) {
            progress = n;
            _notify();
          }
        });
      } on LinkError catch (e) {
        if (e.statusCode != 9) rethrow;
        final seconds = photo.mode.seconds + 2;
        throw LinkError(
          'La Radtel rechazó ${photo.mode.title}. Revisa batería, TX habilitada, '
          'FM sin desplazamiento ni scrambler y un límite de TX de al menos $seconds s. Cierra el CPS.',
        );
      }
    }),
  );
  Future<void> cancelImage() => _report(() async {
    await _link?.cancelImage();
  });

  NetPhase phase = NetPhase.offline;
  RadioAccount? account;
  VoiceBridge? _voice;
  String? _saveOnApproval;
  DmrNetwork? _network;
  StreamSubscription<Packet>? _mic;
  TalkState get talk => _voice?.state ?? TalkState.idle;
  int get caller => _voice?.rxSource ?? 0;
  int get losses => _voice?.losses ?? 0;
  int get delivered => _voice?.delivered ?? 0;
  int get voiceSent => _voice?.sent ?? 0;
  int get voiceReceived => _voice?.received ?? 0;

  Future<void> startNetwork(
    RadioAccount config,
    String password, {
    bool remember = false,
  }) async {
    final link = _link;
    if (link == null || locked) throw LinkError.code(4);
    if (config.id != status?.id ||
        config.callsign != status?.callsign.trim().toUpperCase()) {
      throw const LinkError(
        'La identidad debe coincidir con el perfil de la radio',
      );
    }
    config.validate();
    _stopReading();
    message = null;
    networkMessage = null;
    account = config;
    final number = ++_netEpoch;
    void fail(String reason) {
      if (number == _netEpoch) unawaited(stopNetwork(reason: reason));
    }

    final create = config.isTerminal ? OpenTerminal.new : Homebrew.new;
    final net = create(
      config,
      onState: (next, reason) {
        if (number != _netEpoch) return;
        phase = next;
        if (next == NetPhase.failed) {
          fail(reason ?? 'No se pudo conectar a la red');
          return;
        }
        _notify();
        if (next == NetPhase.online) {
          unawaited(_beginAudio(number, config, link, fail));
        }
      },
      onFrame: (f) {
        if (number == _netEpoch) _voice?.fromMaster(f);
      },
    );
    _network = net;
    _saveOnApproval = remember ? password : null;
    try {
      await net.connect(password);
    } catch (e) {
      if (number == _netEpoch) await stopNetwork(reason: readable(e));
    }
  }

  Future<void> _beginAudio(
    int number,
    RadioAccount a,
    RadioLink link,
    void Function(String) fail,
  ) async {
    if (number != _netEpoch) return;
    _openingAudio = true;
    _notify();
    try {
      final s = await link.internet(
        true,
        destination: a.destination,
        private: a.private,
      );
      if (number != _netEpoch) return;
      if (!s.linked) throw LinkError.code(10);
      final requested = _saveOnApproval;
      _saveOnApproval = null;
      if (requested != null) {
        unawaited(
          vault.save(a, requested).catchError((Object _) {
            if (number == _netEpoch) {
              tell('No fue posible guardar la clave en el dispositivo.');
            }
          }),
        );
      }
      final net = _network!;
      final voice = VoiceBridge(
        a,
        toRadio: link.listenAudio,
        toNetwork: net.send,
        radioRecoversLoss: hasDmrRecovery(s.version),
        changed: _notify,
        failure: fail,
      );
      _voice = voice;
      _mic = link.events.listen((p) {
        if (number == _netEpoch) voice.fromDevice(p);
      });
    } catch (e) {
      fail(readable(e));
    } finally {
      if (number == _netEpoch) {
        _openingAudio = false;
        _notify();
      }
    }
  }

  void _clearNetwork() {
    _saveOnApproval = null;
    ++_netEpoch;
    _mic?.cancel();
    _mic = null;
    final voice = _voice;
    _voice = null;
    voice?.dispose();
    _network?.close();
    _network = null;
    _openingAudio = false;
    account = null;
  }

  Future<void> stopNetwork({String? reason}) async {
    if (_stopping) return;
    _stopping = true;
    final link = _link;
    final needsOff = _openingAudio || link?.linked == true;
    _clearNetwork();
    final epoch = _epoch;
    phase = reason == null ? NetPhase.offline : NetPhase.failed;
    networkMessage = reason;
    _notify();
    try {
      if (needsOff && link?.active == true) await link!.internet(false);
    } catch (_) {
      if (epoch == _epoch) {
        await disconnect(
          reason: 'Se cerró el enlace de voz. Suelta el PTT y pulsa Back.',
        );
      }
    } finally {
      if (epoch == _epoch) {
        _stopping = false;
        _notify();
      }
    }
  }

  Future<void> disconnect({String? reason}) async {
    ++_epoch;
    stopScan();
    _stopReading();
    _clearNetwork();
    final link = _link;
    _link = null;
    status = null;
    _beforePhoto = null;
    state = RadioState.off;
    channels.clear();
    phase = NetPhase.offline;
    peer = null;
    searched = false;
    peers.clear();
    progress = 0;
    _stopping = false;
    working = false;
    awaitingSave = false;
    networkMessage = null;
    message = reason;
    _notify();
    await link?.close();
  }

  void visibilityChanged(bool visible) {
    if (online) {
      // Give the radio a fresh status request at each transition. A transfer
      // or command already in flight has its own acknowledgements.
      unawaited(_link!.checkSession());
    } else if (!visible && state != RadioState.off) {
      unawaited(disconnect(reason: 'Vuelve a enlazar con la app visible.'));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(disconnect());
    super.dispose();
  }
}
