import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/meal_planner_controller.dart';
import 'planner_wizard.dart' show plannerProblemText;

/// The recipes the user said never to suggest again, with a search box and "Allow again" (#75). Listed
/// lazily, so a long list stays quick to open.
class PlannerExcludedPage extends StatefulWidget {
  const PlannerExcludedPage({required this.controller, super.key});

  final MealPlannerController controller;

  @override
  State<PlannerExcludedPage> createState() => _PlannerExcludedPageState();
}

class _PlannerExcludedPageState extends State<PlannerExcludedPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(builder: _content),
    );
  }

  Widget _content(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(backgroundColor: colors.canvas, title: const Text('Excluded recipes')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (BuildContext context, Widget? child) {
            final List<MapEntry<String, String>> all = widget.controller.document.excluded.entries.toList()
              ..sort((MapEntry<String, String> a, MapEntry<String, String> b) =>
                  a.value.toLowerCase().compareTo(b.value.toLowerCase()));
            final String q = _query.trim().toLowerCase();
            final List<MapEntry<String, String>> shown = <MapEntry<String, String>>[
              for (final MapEntry<String, String> e in all)
                if (q.isEmpty || e.value.toLowerCase().contains(q)) e,
            ];
            return Column(
              children: <Widget>[
                Padding(
                  padding: context.fmDense(const EdgeInsets.fromLTRB(16, 8, 16, 8)),
                  child: TextField(
                    key: const Key('planner-excluded-search'),
                    onChanged: (String v) => setState(() => _query = v),
                    decoration:
                        const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search excluded recipes'),
                  ),
                ),
                Expanded(
                  child: all.isEmpty
                      ? _note(colors, 'key',
                          'Nothing excluded. A recipe you turn away three times can be hidden here for good.')
                      : shown.isEmpty
                          ? _note(colors, 'none', 'No excluded recipe matches that.')
                          : ListView.builder(
                              key: const Key('planner-excluded-list'),
                              itemCount: shown.length,
                              itemBuilder: (BuildContext context, int i) {
                                final MapEntry<String, String> e = shown[i];
                                return ListTile(
                                  key: Key('planner-excluded-row-${e.key}'),
                                  title: Text(e.value.isEmpty ? 'A removed recipe' : e.value),
                                  trailing: TextButton(
                                    key: Key('planner-allow-${e.key}'),
                                    onPressed: () async {
                                      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
                                      if (!await widget.controller.allowAgain(e.key)) {
                                        messenger.showSnackBar(
                                          SnackBar(content: Text(plannerProblemText(widget.controller.problem))),
                                        );
                                      }
                                    },
                                    child: const Text('Allow again'),
                                  ),
                                );
                              },
                            ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _note(FmColorScheme colors, String key, String text) => Center(
        key: Key('planner-excluded-note-$key'),
        child: Padding(
          padding: context.fmDense(const EdgeInsets.all(24)),
          child:
              Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant)),
        ),
      );
}
