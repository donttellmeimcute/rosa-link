// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import '../controller.dart';
import '../radio/memory.dart';
import '../radio/protocol.dart';
import 'design.dart';
import 'pair.dart';
import 'radio.dart';
import 'editor.dart';

class MemoriesPage extends StatefulWidget {
  const MemoriesPage(this.app, {super.key, required this.go});
  final RadioController app;
  final ValueChanged<int> go;
  @override
  State<MemoriesPage> createState() => _MemoriesPageState();
}

class _MemoriesPageState extends State<MemoriesPage> {
  final search = TextEditingController();
  bool loading = false;
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> open(int n, {bool create = false}) async {
    final app = widget.app;
    if (loading || app.locked) return;
    setState(() => loading = true);
    try {
      final current = await app.load(n);
      if (!mounted) return;
      if (create && current.valid) {
        toast(
          context,
          'La memoria ${memoryNo(n)} ya contiene ${current.name}. Ábrela con el lápiz.',
        );
        await app.readChannels();
        return;
      }
      // A previous save notice would cover the next editor's review button.
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      final done = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => MemoryEditor(app, current)),
      );
      if (!mounted) return;
      if (done == true) {
        search.clear();
        toast(
          context,
          'Canal ${memoryNo(n)} guardado y verificado en la radio.',
        );
      }
      if (app.online && app.channels.isEmpty) await app.readChannels();
    } catch (e) {
      if (mounted) toast(context, readable(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> create() async {
    final app = widget.app;
    final n = List.generate(
      990,
      (i) => i + 1,
    ).where((i) => !app.channels.containsKey(i)).firstOrNull;
    if (n == null) {
      toast(context, 'Las 990 memorias ya están ocupadas.');
      return;
    }
    final choice = await sheet<int>(context, _NewNumber(n, app));
    if (choice != null && mounted) await open(choice, create: true);
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final filter = search.text.trim().toLowerCase().replaceAll(',', '.');
    final rows =
        app.channels.values
            .where(
              (x) =>
                  '${memoryNo(x.index)} ${x.name} ${formatMHz(x.rx)} ${modeName(x.mode)}'
                      .toLowerCase()
                      .contains(filter) ||
                  x.tx != 0 && formatMHz(x.tx).contains(filter),
            )
            .toList()
          ..sort((a, b) => a.index.compareTo(b.index));
    final blocked = app.locked || loading;
    final c = context.colors;
    if (!app.online) {
      return PageBody(
        children: [
          const Headline('Canales'),
          ConnectNotice(
            () => widget.go(0),
            detail:
                'Lee, sintoniza y edita las memorias guardadas en tu radio. Cada cambio se confirma en el equipo.',
          ),
        ],
      );
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: RefreshIndicator(
          onRefresh: app.readChannels,
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  context.narrow ? 16 : 22,
                  10,
                  16,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Headline(
                        'Canales',
                        action: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              onPressed: blocked || app.readingList
                                  ? null
                                  : app.readChannels,
                              tooltip: 'Leer de nuevo',
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                            IconButton.filled(
                              onPressed: blocked ? null : create,
                              tooltip: 'Nuevo canal',
                              icon: const Icon(Icons.add_rounded),
                              style: IconButton.styleFrom(
                                foregroundColor: c.onBrand,
                                backgroundColor: c.brand,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (app.message != null)
                        Notice(app.message!, dismiss: app.clearMessage),
                      if (app.imageBusy || app.networkBusy)
                        const Notice(
                          'Cierra la sesión DMR o termina el envío de imagen antes de editar.',
                          warning: false,
                        ),
                      TextField(
                        controller: search,
                        autocorrect: false,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Nombre, MHz o modo',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: filter.isEmpty
                              ? null
                              : IconButton(
                                  onPressed: () {
                                    search.clear();
                                    setState(() {});
                                  },
                                  icon: const Icon(Icons.cancel_rounded),
                                  tooltip: 'Limpiar',
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Caption(
                        app.readingList
                            ? 'Leyendo memorias…  ${app.channels.length}'
                            : filter.isEmpty
                            ? '${rows.length} memoria${rows.length == 1 ? '' : 's'}   ·   Toca un canal para sintonizar'
                            : '${rows.length} coincidencia${rows.length == 1 ? '' : 's'}',
                      ),
                      if (app.readingList || loading) ...[
                        const SizedBox(height: 8),
                        const LinearProgressIndicator(),
                      ],
                      const SizedBox(height: 12),
                      if (!app.readingList && rows.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            filter.isEmpty
                                ? 'Crea una memoria con +.'
                                : 'Prueba con otra frecuencia o nombre.',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  context.narrow ? 14 : 20,
                  0,
                  context.narrow ? 14 : 20,
                  24,
                ),
                sliver: SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final x = rows[i];
                    return ClipRRect(
                      borderRadius: BorderRadius.vertical(
                        top: i == 0 ? const Radius.circular(20) : Radius.zero,
                        bottom: i == rows.length - 1
                            ? const Radius.circular(20)
                            : Radius.zero,
                      ),
                      child: ColoredBox(
                        color: c.surface,
                        child: Column(
                          children: [
                            ChannelLine(
                              x,
                              current: x.index == app.status?.memory,
                              onTap: blocked
                                  ? null
                                  : () async {
                                      await app.select(x.index);
                                      if (mounted &&
                                          app.status?.memory == x.index) {
                                        widget.go(0);
                                      }
                                    },
                              edit: blocked ? null : () => open(x.index),
                            ),
                            if (i != rows.length - 1) const Divider(indent: 58),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NewNumber extends StatefulWidget {
  const _NewNumber(this.suggestion, this.app);
  final int suggestion;
  final RadioController app;
  @override
  State<_NewNumber> createState() => _NewNumberState();
}

class _NewNumberState extends State<_NewNumber> {
  late final field = TextEditingController(text: widget.suggestion.toString());
  String? warning;
  void next() {
    final i = int.tryParse(field.text) ?? 0;
    if (i < 1 || i > 990) {
      setState(() => warning = 'Elige un número del 1 al 990');
      return;
    }
    if (widget.app.channels.containsKey(i)) {
      setState(() => warning = 'Ese canal ya existe. Elige otro número.');
      return;
    }
    Navigator.pop(context, i);
  }

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Headline('Nuevo canal'),
      Entry(
        'Número de memoria',
        field,
        numeric: true,
        limit: 3,
        submit: next,
        auto: true,
      ),
      const SizedBox(height: 12),
      const Caption(
        'La app comprueba que la memoria esté libre antes de abrir el editor.',
      ),
      if (warning != null) Notice(warning!),
      const SizedBox(height: 20),
      ActionButton('Continuar', next),
    ],
  );
}
