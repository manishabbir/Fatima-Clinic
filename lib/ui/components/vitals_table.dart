import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'vital_chip.dart';

class VitalsTable extends StatelessWidget {
  final List<Map<String, dynamic>> visits;

  const VitalsTable({super.key, required this.visits});

  @override
  Widget build(BuildContext context) {
    if (visits.isEmpty) {
      return const Center(child: Text('No vital data available'));
    }

    // Only show visits that have at least one vital
    final vitalVisits = visits.where((v) => _hasAnyVital(v)).toList();
    if (vitalVisits.isEmpty) {
      return const Center(child: Text('No vital data recorded'));
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 16,
        headingRowHeight: 44,
        dataRowMinHeight: 40,
        dataRowMaxHeight: 48,
        columns: [
          const DataColumn(
            label: Text('Vital', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ...vitalVisits.map((v) {
            final ts = v['timestampMillis'] != null
                ? DateTime.fromMillisecondsSinceEpoch(
                    v['timestampMillis'] as int,
                  )
                : (v['timestamp'] as dynamic)?.toDate();
            final label = ts != null
                ? DateFormat('dd MMM').format(ts)
                : 'Visit';
            return DataColumn(
              label: Text(label, style: const TextStyle(fontSize: 12)),
            );
          }),
        ],
        rows: [
          _vitalRow('BP 🩸', vitalVisits, (v) {
            final bp = v['bloodPressure']?.toString();
            if (bp == null || bp.isEmpty) return const Text('—');
            return VitalChip.bp(value: bp, fontSize: 10);
          }),
          _vitalRow('Pulse ❤️', vitalVisits, (v) {
            final val = v['pulse'];
            if (val == null) return const Text('—');
            return VitalChip.pulse(
              value: val is int ? val : (val as num).toInt(),
              fontSize: 10,
            );
          }),
          _vitalRow('Temp 🌡️', vitalVisits, (v) {
            final val = v['temperature'];
            if (val == null) return const Text('—');
            return VitalChip.temp(
              value: val is double ? val : (val as num).toDouble(),
              fontSize: 10,
            );
          }),
          _vitalRow('BS 🩸', vitalVisits, (v) {
            final val = v['bloodSugar'];
            if (val == null) return const Text('—');
            return VitalChip.bloodSugar(
              value: val is double ? val : (val as num).toDouble(),
              fontSize: 10,
            );
          }),
          _vitalRow('SpO2 💨', vitalVisits, (v) {
            final val = v['spo2'];
            if (val == null) return const Text('—');
            return VitalChip.spo2(
              value: val is int ? val : (val as num).toInt(),
              fontSize: 10,
            );
          }),
          _vitalRow('Weight ⚖️', vitalVisits, (v) {
            final val = v['weight'];
            if (val == null) return const Text('—');
            return Text(
              '${val}kg',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            );
          }),
        ],
      ),
    );
  }

  DataRow _vitalRow(
    String label,
    List<Map<String, dynamic>> visits,
    Widget Function(Map<String, dynamic>) builder,
  ) {
    return DataRow(
      cells: [
        DataCell(
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 12),
          ),
        ),
        ...visits.map((v) => DataCell(builder(v))),
      ],
    );
  }

  bool _hasAnyVital(Map<String, dynamic> v) {
    return v['bloodPressure'] != null ||
        v['pulse'] != null ||
        v['temperature'] != null ||
        v['bloodSugar'] != null ||
        v['spo2'] != null ||
        v['weight'] != null;
  }
}
