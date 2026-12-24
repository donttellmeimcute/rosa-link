// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import '../controller.dart';
import '../dmr/network.dart';
import '../dmr/bridge.dart';
import '../radio/memory.dart';
import 'design.dart';
import 'pair.dart';

String phaseLabel(NetPhase s) => switch (s) {
  NetPhase.offline => 'Desconectado',
  NetPhase.resolving => 'Buscando el servidor…',
  NetPhase.login => 'Enviando el ID…',
  NetPhase.authenticating => 'Validando la clave…',
  NetPhase.configuring => 'Registrando el terminal DMR…',
  NetPhase.online => 'Preparando la radio…',
  NetPhase.failed => 'Conexión interrumpida',
};

class HotspotPage extends StatefulWidget {
  const HotspotPage(this.app, {super.key, required this.go});
  final RadioController app;
  final ValueChanged<int> go;
  @override
  State<HotspotPage> createState() => _HotspotPageState();
}

class _HotspotPageState extends State<HotspotPage> {
  Provider provider = Provider.bm;
  DmrProtocol protocol = Provider.bm.preferred;
  bool get terminal => protocol == DmrProtocol.odtp;
  String get master {
    final host = server.text.trim().toLowerCase();
    return RegExp(
          r'^([0-9]{4,5})\.master\.brandmeister\.network$',
        ).firstMatch(host)?.group(1) ??
        host;
  }

  bool private = true,
      remember = false,
      advanced = false,
      visible = false,
      fetching = false;
  String? error;
  int color = 1, slot = 2;
  final destination = TextEditingController(text: '9990'),
      pass = TextEditingController(),
      port = TextEditingController(text: Provider.bm.preferred.port.toString()),
      suffix = TextEditingController(text: '07'),
      server = TextEditingController(text: Provider.bm.server);
  @override
  void dispose() {
    for (final f in [destination, pass, port, suffix, server]) {
      f.clear();
      f.dispose();
    }
    super.dispose();
  }

  void clearSecret() {
    pass.clear();
    visible = false;
    remember = false;
    error = null;
  }

  void choose(Provider p) {
    if (p == provider) return;
    setState(() {
      provider = p;
      clearSecret();
      server.text = p.server;
      protocol = p.preferred;
      port.text = protocol.port.toString();
      private = p == Provider.bm;
      destination.text = private ? '9990' : '';
    });
  }

  RadioAccount config({bool secretOnly = false}) {
    final s = widget.app.status;
    if (s == null) throw const FormatException('Vuelve a conectar la radio');
    return RadioAccount(
      provider: provider,
      protocol: protocol,
      server: server.text.trim().toLowerCase(),
      port: decimal(port.text, 1, 65535, 'Puerto'),
      callsign: s.callsign.trim().toUpperCase(),
      id: s.id,
      essid: terminal ? 0 : decimal(suffix.text, 0, 99, 'Sufijo'),
      destination: secretOnly
          ? 1
          : decimal(destination.text, 1, 0xfffffe, 'Destino'),
      private: private,
      slot: slot,
      color: color,
    )..validate();
  }

  Future<void> saved(bool forget) async {
    if (fetching) return;
    setState(() {
      fetching = true;
      error = null;
    });
    try {
      final a = config(secretOnly: true);
      if (forget) {
        await widget.app.vault.forget(a);
        if (!mounted) return;
        clearSecret();
        toast(context, 'Clave eliminada para este servidor e ID.');
      } else {
        final key = await widget.app.vault.read(a);
        if (!mounted ||
            !widget.app.online ||
            config(secretOnly: true).secretKey != a.secretKey) {
          return;
        }
        if (key == null) {
          throw FormatException(
            terminal
                ? 'No hay una clave ODTP guardada para este servidor e ID'
                : 'No hay una clave guardada para este servidor, ID y sufijo',
          );
        }
        pass.text = key;
        visible = false;
        remember = true;
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'No se pudo acceder al almacén seguro.',
        );
      }
    } finally {
      if (mounted) setState(() => fetching = false);
    }
  }

  Widget _portField() => Entry(
    'Puerto UDP',
    port,
    numeric: true,
    limit: 5,
    enabled: !fetching,
    onChanged: (_) => setState(clearSecret),
  );

  Future<void> connect() async {
    final app = widget.app;
    FocusScope.of(context).unfocus();
    setState(() => error = null);
    try {
      final a = config();
      if (pass.text.isEmpty) {
        throw const FormatException('Introduce la clave de hotspot');
      }
      final value = pass.text;
      pass.clear();
      visible = false;
      await app.startNetwork(a, value, remember: remember);
    } catch (e) {
      if (mounted) setState(() => error = readable(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.app, c = context.colors;
    final s = a.status;
    final active = a.networkBusy;
    return PageBody(
      id: active ? 'dmr-live' : 'dmr-setup',
      children: [
        const Headline('Hotspot DMR'),
        if (!a.online || s == null) ...[
          ConnectNotice(
            () => widget.go(0),
            detail:
                'Usa el micrófono, el altavoz y el PTT de la radio con BrandMeister o TGIF. El teléfono aporta la conexión a internet.',
          ),
          const SizedBox(height: 22),
          const Caption(
            'El modo de voz por internet mantiene apagada la transmisión por antena. Ten a mano tu clave de hotspot, distinta de la contraseña de tu cuenta.',
          ),
        ] else if (active) ...[
          if (a.live)
            _OnAir(a)
          else ...[
            const SizedBox(height: 18),
            const LinearProgressIndicator(),
            const SizedBox(height: 20),
            Text(
              a.account?.provider.title ?? provider.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 7),
            Semantics(
              liveRegion: true,
              child: Text(
                a.phase == NetPhase.configuring && a.account?.isTerminal == true
                    ? 'Confirmando la suscripción de voz…'
                    : phaseLabel(a.phase),
              ),
            ),
            const SizedBox(height: 16),
            const Caption(
              'Deja el PTT suelto hasta que la radio indique «Internet · Sin RF».',
            ),
          ],
          const SizedBox(height: 26),
          ActionButton(
            a.live ? 'Desconectar red' : 'Cancelar conexión',
            a.stopNetwork,
            secondary: true,
            icon: Icons.link_off_rounded,
          ),
        ] else ...[
          Group(
            lines: false,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 17),
            fill: c.tint,
            children: [
              Row(
                children: [
                  Icon(Icons.public_rounded, color: c.brand),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Voz por internet',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: c.brand,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              const Text(
                'Al conectar, el PTT de la Radtel enviará la voz por el teléfono sin emitir por antena.',
              ),
              const SizedBox(height: 10),
              Caption('${s.callsign}   ·   ID ${s.id}', bold: true),
            ],
          ),
          if (a.imageBusy) ...[
            const Notice(
              'Termina la transferencia SSTV antes de conectar a la red.',
              warning: false,
            ),
            ActionButton('Ver SSTV', () => widget.go(3), secondary: true),
          ] else ...[
            const Section('Red'),
            if (context.narrow)
              SelectField('Red', provider, {
                for (final item in Provider.values) item: item.title,
              }, choose)
            else
              SegmentedButton<Provider>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  minimumSize: const WidgetStatePropertyAll(Size(48, 50)),
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (s) =>
                        s.contains(WidgetState.selected) ? c.brand : c.surface,
                  ),
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (s) =>
                        s.contains(WidgetState.selected) ? c.onBrand : c.soft,
                  ),
                  side: WidgetStatePropertyAll(BorderSide(color: c.contour)),
                ),
                segments: [
                  for (final p in Provider.values)
                    ButtonSegment(
                      value: p,
                      label: Text(
                        p.title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
                selected: {provider},
                onSelectionChanged: (set) => choose(set.single),
              ),
            const SizedBox(height: 16),
            FormPair(
              SelectField(
                'Llamada',
                private,
                {true: 'Privada', false: 'Grupo'},
                (v) => setState(() {
                  if (private != v) {
                    destination.clear();
                    private = v;
                  }
                }),
              ),
              Entry(
                private ? 'ID destino' : 'Grupo',
                destination,
                numeric: true,
                limit: 8,
              ),
            ),
            if (provider == Provider.bm)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    private = true;
                    destination.text = '9990';
                  }),
                  icon: const Icon(Icons.record_voice_over_outlined, size: 20),
                  label: const Text('Usar eco privado 9990'),
                ),
              ),
            const SizedBox(height: 10),
            Group(
              lines: false,
              children: [
                ListTile(
                  title: const Text('Servidor y conexión'),
                  subtitle: Caption(
                    terminal
                        ? '$master  ·  ODTP  ·  UDP ${port.text}'
                        : '${server.text}  ·  ID ${s.id}-${suffix.text.padLeft(2, '0')}  ·  TS$slot  ·  CC$color',
                  ),
                  trailing: Icon(
                    advanced
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                  ),
                  onTap: () => setState(() => advanced = !advanced),
                ),
                if (advanced)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 5, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (provider == Provider.bm) ...[
                          SelectField(
                            'Protocolo',
                            protocol,
                            {for (final p in DmrProtocol.values) p: p.label},
                            (p) => setState(() {
                              if (protocol == p) return;
                              clearSecret();
                              protocol = p;
                              port.text = p.port.toString();
                            }),
                            enabled: !fetching,
                          ),
                          const SizedBox(height: 13),
                        ],
                        Entry(
                          'Servidor',
                          server,
                          enabled: !fetching,
                          limit: 253,
                          onChanged: (_) => setState(clearSecret),
                        ),
                        const SizedBox(height: 13),
                        if (terminal) ...[
                          _portField(),
                          const SizedBox(height: 10),
                          const Caption(
                            'Se usa el ID de la Radtel sin sufijo, ranura ni color. Cierra otras sesiones ODTP con ese ID antes de conectar.',
                          ),
                        ] else ...[
                          FormPair(
                            _portField(),
                            Entry(
                              'Sufijo ESSID',
                              suffix,
                              numeric: true,
                              limit: 2,
                              enabled: !fetching,
                              onChanged: (_) => setState(clearSecret),
                            ),
                          ),
                          const SizedBox(height: 13),
                          FormPair(
                            SelectField('Ranura', slot, {
                              1: 'TS1',
                              2: 'TS2',
                            }, (v) => setState(() => slot = v)),
                            SelectField('Color', color, {
                              for (int i = 0; i < 16; i++) i: 'CC$i',
                            }, (v) => setState(() => color = v)),
                          ),
                          const SizedBox(height: 10),
                          const Caption(
                            'Usa un sufijo distinto al de tu Pi-Star. La referencia virtual de 438.800 MHz de Homebrew no cambia el VFO de la Radtel.',
                          ),
                        ],
                        TextButton(
                          onPressed: () => setState(() {
                            clearSecret();
                            server.text = provider.server;
                            protocol = provider.preferred;
                            port.text = protocol.port.toString();
                          }),
                          child: const Text('Restablecer servidor'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const Section('Acceso'),
            Entry(
              'Clave de hotspot',
              pass,
              enabled: !fetching,
              secret: !visible,
              limit: 256,
              action: IconButton(
                tooltip: visible ? 'Ocultar clave' : 'Mostrar clave',
                onPressed: () => setState(() => visible = !visible),
                icon: Icon(
                  visible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Guardar en este teléfono'),
              value: remember,
              onChanged: fetching ? null : (v) => setState(() => remember = v),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: fetching ? null : () => saved(false),
                  child: const Text('Usar clave guardada'),
                ),
                TextButton(
                  onPressed: fetching ? null : () => saved(true),
                  child: const Text('Olvidar clave'),
                ),
              ],
            ),
            if (error != null || a.networkMessage != null || a.message != null)
              Notice(error ?? a.networkMessage ?? a.message!),
            const SizedBox(height: 12),
            ActionButton(
              'Conectar a ${provider.title}',
              a.locked || fetching ? null : connect,
              icon: Icons.link_rounded,
            ),
            const SizedBox(height: 14),
            const Caption(
              'El servidor recibe tu ID y la voz que envías. Las llamadas privadas tampoco cifran el audio. La sesión sigue activa al cambiar de app hasta que desconectes o se pierda el enlace.',
            ),
          ],
        ],
      ],
    );
  }
}

class _OnAir extends StatelessWidget {
  const _OnAir(this.app);
  final RadioController app;
  @override
  Widget build(BuildContext context) {
    final a = app.account, c = context.colors;
    if (a == null) return const SizedBox();
    final state = app.talk;
    final speaking = state == TalkState.sending,
        listening = state == TalkState.receiving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Group(
          lines: false,
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Icon(Icons.public_rounded, color: c.ok, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    a.provider.title,
                    style: TextStyle(color: c.ok, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 23),
            Caption(
              listening
                  ? 'Recibiendo de'
                  : a.private
                  ? 'Llamada privada'
                  : 'Grupo',
              center: true,
            ),
            Text(
              '${listening ? app.caller : a.destination}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFeatures: numbers,
                fontSize: 40,
                color: c.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.tint,
                  shape: BoxShape.circle,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Icon(
                    speaking
                        ? Icons.mic_rounded
                        : listening
                        ? Icons.volume_up_rounded
                        : Icons.graphic_eq_rounded,
                    size: 52,
                    color: c.brand,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Semantics(
              liveRegion: true,
              child: Text(
                speaking
                    ? 'Hablando'
                    : listening
                    ? 'Escuchando'
                    : 'Listo para hablar',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 7),
            Caption(
              a.isTerminal
                  ? 'Internet  ·  Sin RF  ·  ODTP'
                  : 'Internet  ·  Sin RF  ·  TS${a.slot}',
              center: true,
              tone: c.ok,
              bold: true,
            ),
            const SizedBox(height: 10),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          speaking
              ? 'Suelta el PTT para escuchar.'
              : listening
              ? 'Espera a que termine la llamada para responder.'
              : 'Mantén el PTT físico y habla al micrófono de la Radtel. Suelta para escuchar.',
        ),
        const SizedBox(height: 10),
        Caption('${a.server}  ·  ID ${a.terminal}'),
        if (app.delivered > 0) ...[
          const SizedBox(height: 6),
          Caption(
            'Bloques de voz  ·  Enviados ${app.voiceSent}  ·  Recibidos ${app.voiceReceived}',
            center: true,
          ),
          Caption(
            'Ausentes  ${app.losses}',
            center: true,
            tone: app.losses > 0 ? c.ink : c.ok,
          ),
        ],
      ],
    );
  }
}
