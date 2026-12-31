import 'dart:math' as math;

class ArDepthMotionSample {
  const ArDepthMotionSample({
    required this.timestamp,
    required this.xMetres,
    required this.yMetres,
    required this.zMetres,
    required this.confidence,
    required this.trackingState,
  });

  final Duration timestamp;
  final double xMetres;
  final double yMetres;
  final double zMetres;
  final double confidence;
  final String trackingState;

  bool get hasValidPosition =>
      xMetres.isFinite && yMetres.isFinite && zMetres.isFinite;

  bool get hasValidConfidence =>
      confidence.isFinite && confidence >= 0 && confidence <= 1;

  factory ArDepthMotionSample.fromMap(Map<Object?, Object?> map) {
    final timestampUs = map['timestampUs'];
    if (timestampUs is! int || timestampUs < 0) {
      throw const FormatException('Invalid AR depth timestamp.');
    }
    final sample = ArDepthMotionSample(
      timestamp: Duration(microseconds: timestampUs),
      xMetres: _number(map['xMetres']),
      yMetres: _number(map['yMetres']),
      zMetres: _number(map['zMetres']),
      confidence: _number(map['confidence']),
      trackingState: map['trackingState'] is String
          ? map['trackingState'] as String : 'unknown',
    );
    if (!sample.hasValidConfidence) {
      throw const FormatException('Invalid AR depth confidence.');
    }
    return sample;
  }

  static double _number(Object? value) {
    if (value is! num || !value.isFinite) {
      throw const FormatException('Invalid AR depth motion sample.');
    }
    return value.toDouble();
  }

  double distanceTo(ArDepthMotionSample other) {
    final dx = other.xMetres - xMetres;
    final dy = other.yMetres - yMetres;
    final dz = other.zMetres - zMetres;
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }
}
