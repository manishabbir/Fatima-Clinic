import 'package:flutter/material.dart';

/// Returns color based on vital value range
Color vitalColor(double value, VitalType type) {
  switch (type) {
    case VitalType.bpSystolic:
      if (value >= 140) return Colors.red;
      if (value >= 130) return Colors.orange;
      return Colors.green;
    case VitalType.bpDiastolic:
      if (value >= 90) return Colors.red;
      if (value >= 85) return Colors.orange;
      return Colors.green;
    case VitalType.pulse:
      if (value >= 100 || value <= 60) return Colors.red;
      if (value >= 90 || value <= 65) return Colors.orange;
      return Colors.green;
    case VitalType.temperature:
      if (value >= 38) return Colors.red;
      if (value >= 37.5) return Colors.orange;
      return Colors.green;
    case VitalType.bloodSugar:
      if (value >= 180 || value <= 70) return Colors.red;
      if (value >= 140 || value <= 80) return Colors.orange;
      return Colors.green;
  }
}

IconData vitalIcon(VitalType type) {
  switch (type) {
    case VitalType.bpSystolic:
    case VitalType.bpDiastolic:
      return Icons.favorite_border;
    case VitalType.pulse:
      return Icons.monitor_heart_outlined;
    case VitalType.temperature:
      return Icons.device_thermostat;
    case VitalType.bloodSugar:
      return Icons.water_drop_outlined;
  }
}

String vitalLabel(VitalType type) {
  switch (type) {
    case VitalType.bpSystolic:
      return 'BP';
    case VitalType.bpDiastolic:
      return 'BP';
    case VitalType.pulse:
      return 'Pulse';
    case VitalType.temperature:
      return 'Temp';
    case VitalType.bloodSugar:
      return 'BS';
  }
}

enum VitalType { bpSystolic, bpDiastolic, pulse, temperature, bloodSugar }

class VitalChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final IconData? icon;
  final double fontSize;

  const VitalChip({
    super.key,
    required this.label,
    required this.value,
    required this.color,
    this.icon,
    this.fontSize = 11,
  });

  factory VitalChip.bp({required String value, double fontSize = 11}) {
    final parts = value.split('/');
    final systolic = double.tryParse(parts.isNotEmpty ? parts[0] : '0') ?? 0;
    final diastolic = double.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0;
    final color = [
      vitalColor(systolic, VitalType.bpSystolic),
      vitalColor(diastolic, VitalType.bpDiastolic),
    ].reduce((a, b) => a.value > b.value ? a : b);
    return VitalChip(
      label: 'BP',
      value: value,
      color: color,
      icon: Icons.favorite_border,
      fontSize: fontSize,
    );
  }

  factory VitalChip.pulse({required int value, double fontSize = 11}) {
    final color = vitalColor(value.toDouble(), VitalType.pulse);
    return VitalChip(
      label: 'Pulse',
      value: '$value',
      color: color,
      icon: Icons.monitor_heart_outlined,
      fontSize: fontSize,
    );
  }

  factory VitalChip.temp({required double value, double fontSize = 11}) {
    final color = vitalColor(value, VitalType.temperature);
    return VitalChip(
      label: 'Temp',
      value: '${value.toStringAsFixed(1)}°C',
      color: color,
      icon: Icons.device_thermostat,
      fontSize: fontSize,
    );
  }

  factory VitalChip.bloodSugar({required double value, double fontSize = 11}) {
    final color = vitalColor(value, VitalType.bloodSugar);
    return VitalChip(
      label: 'BS',
      value: '${value.toInt()}',
      color: color,
      icon: Icons.water_drop_outlined,
      fontSize: fontSize,
    );
  }

  factory VitalChip.spo2({required int value, double fontSize = 11}) {
    final color = value < 94
        ? Colors.red
        : value < 96
        ? Colors.orange
        : Colors.green;
    return VitalChip(
      label: 'SpO2',
      value: '$value%',
      color: color,
      icon: Icons.air,
      fontSize: fontSize,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon ?? Icons.circle, size: fontSize - 2, color: color),
          const SizedBox(width: 4),
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: fontSize,
              color: Colors.grey[700],
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
