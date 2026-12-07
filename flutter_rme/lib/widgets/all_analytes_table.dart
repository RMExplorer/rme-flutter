// File: all_analytes_table.dart
import 'package:flutter/material.dart';
import '../models/crm_item.dart';

/// Lists unique analyte names (already filtered by the parent). Tapping a row
/// selects it; the trailing chevron expands it to show the CRMs that contain
/// that analyte. Selection/expansion state lives in the parent so it survives
/// navigating to a CRM details view and back.
// class AllAnalytesTable extends StatefulWidget {
class AllAnalytesTable extends StatelessWidget {

  /// Constructs an [AllAnalytesTable].
  const AllAnalytesTable({
    super.key,
    required this.analyteNames,
    required this.crmsByAnalyte,
    required this.selectedAnalyte,
    required this.expandedAnalytes,
    required this.onAnalyteTapped,
    required this.onToggleExpanded,
    required this.onCrmTapped,
  });

  final List<String> analyteNames;
  final Map<String, List<CrmItem>> crmsByAnalyte;
  final String? selectedAnalyte;
  final Set<String> expandedAnalytes;
  final ValueChanged<String> onAnalyteTapped;
  final ValueChanged<String> onToggleExpanded;
  final ValueChanged<CrmItem> onCrmTapped;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final background = Theme.of(context).brightness == Brightness.light
        ? Colors.white
        : scheme.surface;

    final headerStyle = Theme.of(context)
        .textTheme
        .titleSmall
        ?.copyWith(fontWeight: FontWeight.bold, color: scheme.onSurface);

    return Material(
      color: background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              border: Border(
                bottom: BorderSide(color: scheme.outline, width: 2),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Analyte',
                    style: headerStyle,
                  ),
                ),
                SizedBox(
                  width: 48,
                  child: Text(
                    'CRMs',
                    textAlign: TextAlign.center,
                    style: headerStyle,
                  ),
                ),
              ],
            ),
          ),
          for (final name in analyteNames) ...[
            Builder(builder: (context) {
              final crms = crmsByAnalyte[name] ?? const <CrmItem>[];
              final isSelected = name == selectedAnalyte;
              final isExpanded = expandedAnalytes.contains(name);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    selected: isSelected,
                    selectedTileColor: scheme.primaryContainer,
                    selectedColor: scheme.onPrimaryContainer,
                    title: Text(name),
                    subtitle: Text(
                      '${crms.length} CRM${crms.length == 1 ? '' : 's'}',
                    ),
                    onTap: () => onAnalyteTapped(name),
                    trailing: IconButton(
                      tooltip: isExpanded ? 'Hide CRMs' : 'Show CRMs',
                      onPressed: () => onToggleExpanded(name),
                      icon: AnimatedRotation(
                        turns: isExpanded ? 0.5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: const Icon(Icons.expand_more),
                      ),
                    ),
                  ),
                  if (isExpanded)
                    for (final crm in crms)
                      ListTile(
                        dense: true,
                        contentPadding:
                            const EdgeInsets.only(left: 32, right: 16),
                        tileColor: scheme.surfaceContainerHighest
                            .withValues(alpha: 0.4),
                        title: Text(crm.name),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => onCrmTapped(crm),
                      ),
                  const Divider(height: 1),
                ],
              );
            }),
          ],
        ],
      ),
    );
  }
}
