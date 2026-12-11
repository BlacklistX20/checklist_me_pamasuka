import 'package:flutter/material.dart';

import '../models/site_checklist_config.dart';
import 'section_card.dart';
import 'unit_input_field.dart';

class SiteChecklistCard extends StatelessWidget {
  final ChecklistCardSpec spec;
  final Map<String, TextEditingController> controllers;
  final Map<String, String> selections;
  final void Function(String id, String value) onSelect;
  final List<Widget> photos;
  final bool embedded;
  final bool autoCalculated;
  final Map<String, String> ocrValues;

  const SiteChecklistCard({
    super.key,
    required this.spec,
    required this.controllers,
    required this.selections,
    required this.onSelect,
    this.photos = const [],
    this.embedded = false,
    this.autoCalculated = false,
    this.ocrValues = const {},
  });

  Widget field(ChecklistFieldSpec f) {
    if (f.options.isNotEmpty) {
      final current = selections[f.id];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            f.label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 3),
          DropdownButtonFormField<String>(
            key: ValueKey('${f.id}:$current'),
            initialValue: f.options.contains(current) ? current : null,
            isExpanded: true,
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            ),
            style: const TextStyle(fontSize: 12, color: Colors.black87),
            hint: const Text('Pilih', style: TextStyle(fontSize: 12)),
            items: [
              for (final option in f.options)
                DropdownMenuItem(value: option, child: Text(option)),
            ],
            onChanged: (value) {
              if (value != null) {
                onSelect(f.id, value);
              }
            },
          ),
        ],
      );
    }

    if (spec.isOff(selections)) {
      return TextFormField(
        key: ValueKey('off:${f.id}'),
        initialValue: '-',
        enabled: false,
        decoration: InputDecoration(
          labelText: f.label,
          suffixText: f.unit,
          isDense: true,
        ),
      );
    }

    if (f.readOnly && f.fixed == null) {
      return InputDecorator(
        decoration: InputDecoration(
          labelText: f.label,
          enabled: false,
          border: const OutlineInputBorder(),
        ),
        child: const Text('Belum diatur', style: TextStyle(fontSize: 12)),
      );
    }

    final calculated = autoCalculated &&
        (f.id.endsWith('.kw') || f.id.endsWith('.occ'));

    final input = UnitInputField(
      label: f.label,
      controller: controllers[f.id]!,
      unit: f.unit,
      enabled: !f.readOnly && !calculated,
      maxValue: f.max,
    );

    if (calculated) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          input,
          const Text('Dihitung otomatis', style: TextStyle(fontSize: 10)),
        ],
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(7),
        border: ocrValues.containsKey(f.id)
            ? Border.all(color: Colors.green, width: 1.5)
            : null,
      ),
      child: Padding(padding: const EdgeInsets.all(2), child: input),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in spec.rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < row.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(child: field(row[i])),
                ],
              ],
            ),
          ),
        if (spec.tank != null)
          Text(
            'Kapasitas ${spec.tank!['capacityLiters']} L '
                '• maksimum ${spec.tank!['maxHeightCm']} cm',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
        if (photos.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 4, children: photos),
      ],
    );

    return embedded ? body : SectionCard(title: spec.title, child: body);
  }
}