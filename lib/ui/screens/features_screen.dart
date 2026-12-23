import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/text.dart';
import '../features.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';

/// "¿Qué quieres hacer?" (CLAUDE.md §5w): todas las funciones de la app por
/// grupo, cada una con una línea que la explica, y un buscador.
class FeaturesScreen extends StatefulWidget {
  const FeaturesScreen({super.key, required this.goTo});

  /// Va a una pestaña (cierra esta pantalla).
  final GoTo goTo;

  @override
  State<FeaturesScreen> createState() => _FeaturesScreenState();
}

class _FeaturesScreenState extends State<FeaturesScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final terms = searchTerms(_search.text);
    final found = [
      for (final f in featuresFor(state))
        if (f.matches(terms)) f,
    ];

    return GlassScaffold(
      appBar: AppBar(title: const Text('¿Qué quieres hacer?')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: SearchBar(
              key: const ValueKey('features-search'),
              controller: _search,
              hintText: 'Busca: tarjeta, respaldo, Excel…',
              elevation: const WidgetStatePropertyAll(0),
              leading: const Padding(
                padding: EdgeInsets.only(left: 8),
                child: Icon(Icons.search_rounded),
              ),
              trailing: [
                if (_search.text.isNotEmpty)
                  IconButton(
                    tooltip: 'Borrar búsqueda',
                    onPressed: () => setState(_search.clear),
                    icon: const Icon(Icons.close_rounded),
                  ),
              ],
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: found.isEmpty
                ? const EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'No encontré esa función',
                    message: 'Prueba con otra palabra, como "pago" o "cuenta".',
                  )
                : ListView(
                    padding: const EdgeInsets.only(bottom: 32),
                    children: [
                      for (final g in FeatureGroup.values)
                        if (found.any((f) => f.group == g)) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                            child: Semantics(
                              header: true,
                              child: Text(
                                g.title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          GlassCard(
                            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              children: [
                                for (final f in found)
                                  if (f.group == g)
                                    ListTile(
                                      leading: Icon(
                                        f.icon,
                                        color: theme.colorScheme.primary,
                                      ),
                                      title: Text(f.name),
                                      subtitle: Text(f.hint),
                                      onTap: () => f.open(context, widget.goTo),
                                    ),
                              ],
                            ),
                          ),
                        ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
