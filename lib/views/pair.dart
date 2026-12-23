// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import '../controller.dart';
import '../device/ble.dart';
import 'design.dart';
import 'mark.dart';

class PairPage extends StatelessWidget {
  const PairPage(this.radio, {super.key});
  final RadioController radio;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final searching = radio.state == RadioState.scanning;
    final opening = radio.state == RadioState.opening;
    final pairing = radio.state == RadioState.confirming;
    final found = radio.peers.values.toList()
      ..sort((a, b) => (b.signal ?? -128).compareTo(a.signal ?? -128));
    final showList = (radio.searched || searching) && !pairing && !opening;
    return PageBody(
      id: 'pair',
      children: [
        if (!pairing) RadioArt(searching: opening || searching),
        if (pairing) const SizedBox(height: 28),
        Text(
          pairing
              ? 'Compara el código'
              : opening
              ? 'Conectando…'
              : showList
              ? 'Radios cercanas'
              : 'Enlaza tu Radtel',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineLarge?.copyWith(
            fontSize: context.narrow ? 27 : 31,
          ),
        ),
        const SizedBox(height: 10),
        if (pairing) ...[
          Text(
            'Comprueba que veas estos seis dígitos en la pantalla de la radio.',
            textAlign: TextAlign.center,
            style: TextStyle(color: c.soft),
          ),
          const SizedBox(height: 26),
          Group(
            fill: c.tint,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
            children: [
              Semantics(
                liveRegion: true,
                label: radio.code?.split('').join(' '),
                excludeSemantics: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    radio.code ?? '------',
                    style: TextStyle(
                      fontSize: 47,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 6,
                      fontFeatures: numbers,
                      color: c.brand,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),
          const _Step(
            'OK',
            'Si coincide, pulsa OK en la Radtel.',
            'El PTT debe estar suelto.',
          ),
          const SizedBox(height: 14),
          const _Step(
            '↩',
            'Si es distinto, vuelve atrás.',
            'Cancela también en el teléfono.',
          ),
          const SizedBox(height: 28),
          ActionButton('Cancelar enlace', radio.disconnect, secondary: true),
        ] else if (opening) ...[
          Caption(radio.peer?.name ?? 'Radtel', center: true),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: CircularProgressIndicator()),
          ),
          TextButton(
            onPressed: radio.disconnect,
            child: const Text('Cancelar'),
          ),
        ] else if (showList) ...[
          const Caption(
            'Elige solo tu RT-950 Pro. Puede aparecer como “walkie-talkie”.',
            center: true,
          ),
          const SizedBox(height: 17),
          if (searching)
            const LinearProgressIndicator(
              semanticsLabel: 'Buscando por Bluetooth',
            ),
          if (found.isNotEmpty) ...[
            const SizedBox(height: 12),
            Group(
              children: [
                for (final d in found)
                  _Candidate(peer: d, onTap: () => radio.connect(d)),
              ],
            ),
          ] else if (!searching) ...[
            const SizedBox(height: 12),
            const Notice(
              'No se encontró la radio. Acércala, abre * → 0 y desconecta otras apps de Bluetooth.',
              warning: false,
            ),
          ],
          const SizedBox(height: 20),
          if (!searching)
            ActionButton(
              'Volver a buscar',
              radio.scan,
              icon: Icons.refresh_rounded,
            ),
          TextButton(
            onPressed: radio.disconnect,
            child: Text(searching ? 'Detener búsqueda' : 'Volver'),
          ),
        ] else ...[
          Text(
            'Controla tu RT-950 Pro por Bluetooth.',
            style: TextStyle(color: c.soft, height: 1.4, fontSize: 17),
            textAlign: TextAlign.center,
          ),
          if (radio.message != null)
            Notice(radio.message!, dismiss: radio.clearMessage),
          const SizedBox(height: 26),
          const _Step(
            '1',
            'En la radio, pulsa * y después 0.',
            'Abre Rosa Link y deja el PTT suelto.',
          ),
          const SizedBox(height: 20),
          const _Step(
            '2',
            'Busca y elige tu radio.',
            'Confirma el mismo código en ambos equipos.',
          ),
          const SizedBox(height: 30),
          ActionButton(
            'Buscar por Bluetooth',
            radio.scan,
            icon: Icons.bluetooth_searching_rounded,
          ),
          const SizedBox(height: 13),
          const Caption(
            'Para voz DMR usa Rosa 1.47s o posterior. Para control y canales basta la 1.47r.',
            center: true,
          ),
        ],
        if (radio.message != null && (opening || pairing || showList))
          Notice(radio.message!, dismiss: radio.clearMessage),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.n, this.name, this.body);
  final String n, name, body;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 38,
          width: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: c.tint),
          child: FittedBox(
            child: Text(
              n,
              style: TextStyle(
                color: c.brand,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 16.5,
                ),
              ),
              const SizedBox(height: 3),
              Caption(body),
            ],
          ),
        ),
      ],
    );
  }
}

class _Candidate extends StatelessWidget {
  const _Candidate({required this.peer, required this.onTap});
  final Peer peer;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(
      Icons.bluetooth_rounded,
      color: context.colors.brand,
      size: 27,
    ),
    title: Text(peer.name),
    subtitle: Caption(
      'Equipo ${peer.shortId}${peer.signal == null ? '' : '  ·  ${peer.signal} dBm'}',
    ),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: onTap,
  );
}

class ConnectNotice extends StatelessWidget {
  const ConnectNotice(this.open, {super.key, required this.detail});
  final VoidCallback open;
  final String detail;
  @override
  Widget build(BuildContext context) => Group(
    lines: false,
    padding: const EdgeInsets.all(20),
    children: [
      Text('Enlaza la Radtel', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 6),
      Text(detail, style: TextStyle(color: context.colors.soft)),
      const SizedBox(height: 18),
      ActionButton(
        'Ir a Radio',
        open,
        secondary: true,
        icon: Icons.bluetooth_rounded,
      ),
    ],
  );
}
