import 'dart:math' as math;
import 'dart:ui';

import '../entities/manual_preview_point.dart';
import '../entities/preview_appearance_review.dart';
import '../entities/preview_frame_identity.dart';
import '../entities/preview_luma_frame.dart';

export '../entities/preview_appearance_review.dart' show PreviewReciprocalEvidence;

enum PreviewMatchStatus {
  matched, incompatible, noMatch, ambiguous, searchBoundary, reverseUnverified,
}

/// A review-only candidate, not a numeric identity confidence or observation.
/// Correlation and margin are heuristic appearance scores, not probabilities.
class PreviewTemplateMatch {
  const PreviewTemplateMatch._(this.status, this.point, this.correlation, this.margin,
    [this.reciprocalEvidence]);
  const PreviewTemplateMatch._failed(PreviewMatchStatus status) : this._(status, null, null, null);

  final PreviewMatchStatus status;
  final Offset? point;
  final double? correlation;
  final double? margin;
  final PreviewReciprocalEvidence? reciprocalEvidence;
}

/// An immutable, manually confirmed patch; no full image or automatically
/// updated template to drift onto another object.
class PreviewTemplateSeed {
  PreviewTemplateSeed._(this.videoUri, this.identity, this.centre, this._centredPixels, this._variance);

  final Uri videoUri;
  final PreviewFrameIdentity identity;
  final (int, int) centre;
  final List<int> _centredPixels;
  final int _variance;
}

/// Local, bounded normalized cross-correlation on a 9x9 luma patch. A small
/// search window and independent peak separation deliberately prefer missing
/// a suggestion to silently switching targets. Thresholds need device data.
class PreviewTemplateTracker {
  const PreviewTemplateTracker();

  static const patchRadius = 4;
  static const searchRadius = 24;
  static const _side = patchRadius * 2 + 1;
  static const _count = _side * _side;
  static const _minVariance = 16 * _count * _count;
  static const _minCorrelation = PreviewReciprocalEvidence.minimumCorrelation;
  static const _minMargin = PreviewReciprocalEvidence.minimumMargin;
  static const _peakSeparation = 2;
  // At most 25 coordinates lie within the excluded 5x5 neighbourhood.
  // The strongest 26 always contain the best independent alternative, if any.
  static const _peakSide = 2 * _peakSeparation + 1;
  static const _peakCapacity = _peakSide * _peakSide + 1;
  static const maximumGap = PreviewReciprocalEvidence.maximumGap;

  PreviewTemplateSeed seed(PreviewLumaFrame frame, ManualPreviewPoint point) {
    if (point.status != PreviewPointStatus.accepted || point.frameIdentity != frame.identity) {
      throw const FormatException('An accepted point on this exact preview is required.');
    }
    return _extract(frame, point.imagePoint, point.videoUri);
  }

  PreviewTemplateSeed _extract(PreviewLumaFrame frame, Offset point, Uri uri) {
    final centre = (point.dx.floor(), point.dy.floor());
    if (!_fits(frame, centre.$1, centre.$2)) {
      throw const FormatException('Object patch extends beyond preview.');
    }
    final pixels = List<int>.generate(_count, (i) => _patchPixel(frame, centre.$1, centre.$2, i));
    final sum = pixels.fold(0, (total, value) => total + value);
    final squares = pixels.fold(0, (total, value) => total + value * value);
    final variance = _count * squares - sum * sum;
    if (variance < _minVariance) throw const FormatException('Object patch has too little texture.');
    // Integer-scaled centring keeps the original NCC numerator exact.
    final centred = pixels.map((pixel) => _count * pixel - sum);
    return PreviewTemplateSeed._(uri, frame.identity, centre, List.unmodifiable(centred), variance);
  }

  PreviewTemplateMatch suggest(PreviewTemplateSeed seed, PreviewLumaFrame frame, Uri videoUri) {
    if (!_compatible(seed, frame, videoUri)) {
      return const PreviewTemplateMatch._failed(PreviewMatchStatus.incompatible);
    }
    return _match(seed, frame);
  }

  /// Only retain a forward match if the candidate patch independently finds
  /// the original seed on the previous raster. Never promotes a candidate
  /// into an accepted point or relaxes the independent peak criteria.
  PreviewTemplateMatch suggestVerified(
    PreviewTemplateSeed seed, PreviewLumaFrame previous,
    PreviewLumaFrame target, Uri videoUri,
  ) {
    if (previous.identity != seed.identity) {
      return const PreviewTemplateMatch._failed(PreviewMatchStatus.incompatible);
    }
    final forward = suggest(seed, target, videoUri);
    if (forward.point == null) return forward;
    final evidence = _reverseEvidence(seed, previous, target, forward);
    if (evidence == null) {
      return const PreviewTemplateMatch._failed(PreviewMatchStatus.reverseUnverified);
    }
    return PreviewTemplateMatch._(forward.status, forward.point, forward.correlation,
      forward.margin, evidence);
  }

  PreviewReciprocalEvidence? _reverseEvidence(PreviewTemplateSeed seed, PreviewLumaFrame previous,
      PreviewLumaFrame target, PreviewTemplateMatch forward) {
    try {
      final reverseSeed = _extract(target, forward.point!, seed.videoUri);
      final reverse = _match(reverseSeed, previous);
      if (reverse.point == null) return null;
      final origin = Offset(seed.centre.$1 + 0.5, seed.centre.$2 + 0.5);
      final residual = (reverse.point! - origin).distance;
      if (residual > PreviewReciprocalEvidence.maximumReverseResidualPixels) return null;
      return _evidence(forward, reverse, residual);
    } on FormatException {
      return null;
    }
  }

  PreviewReciprocalEvidence _evidence(PreviewTemplateMatch forward,
      PreviewTemplateMatch reverse, double residual) => PreviewReciprocalEvidence(
    forwardCorrelation: forward.correlation!, forwardMargin: forward.margin!,
    reverseCorrelation: reverse.correlation!, reverseMargin: reverse.margin!,
    reverseResidualPixels: residual,
  );

  PreviewTemplateMatch _match(PreviewTemplateSeed seed, PreviewLumaFrame frame) {
    final peaks = _search(seed, frame);
    if (peaks.isEmpty) return const PreviewTemplateMatch._failed(PreviewMatchStatus.noMatch);
    final best = peaks.first;
    if (best.score < _minCorrelation) return const PreviewTemplateMatch._failed(PreviewMatchStatus.noMatch);
    if (_onBoundary(best, seed, frame)) {
      return const PreviewTemplateMatch._failed(PreviewMatchStatus.searchBoundary);
    }
    return _decide(best, peaks);
  }

  /// Recheck an already accepted link; the independent appearance thresholds
  /// still apply, and a predicted point is never inserted into the track.
  bool agreesWithReviewedPoint(
    PreviewLumaFrame previous, ManualPreviewPoint prior,
    PreviewLumaFrame current, ManualPreviewPoint reviewed,
  ) {
    if (reviewed.status != PreviewPointStatus.accepted ||
        reviewed.frameIdentity != current.identity || reviewed.videoUri != prior.videoUri) return false;
    try {
      final match = suggestVerified(seed(previous, prior), previous, current, reviewed.videoUri);
      final position = match.point;
      return position != null && (position - reviewed.imagePoint).distance <= 2;
    } on FormatException {
      return false;
    }
  }

  bool _compatible(PreviewTemplateSeed seed, PreviewLumaFrame frame, Uri uri) {
    return uri == seed.videoUri && frame.identity.hasSameRaster(seed.identity) &&
        _compatibleTime(seed.identity, frame.identity);
  }

  bool _compatibleTime(PreviewFrameIdentity earlier, PreviewFrameIdentity later) {
    final start = earlier.nativeTime;
    final end = later.nativeTime;
    if (start == null && end == null) {
      // Legacy standalone preview-only matcher; sessions require indexed rational PTS.
      final gap = later.timestamp - earlier.timestamp;
      return gap > Duration.zero && gap <= maximumGap;
    }
    return start != null && end != null &&
        start.matchesRounded(earlier.timestamp) && end.matchesRounded(later.timestamp) &&
        end.isWithinGapSince(start, maximumGap);
  }

  List<_Peak> _search(PreviewTemplateSeed seed, PreviewLumaFrame frame) {
    final (cx, cy) = seed.centre;
    final peaks = <_Peak>[];
    for (var y = cy - searchRadius; y <= cy + searchRadius; y++) {
      for (var x = cx - searchRadius; x <= cx + searchRadius; x++) {
        if (!_fits(frame, x, y)) continue;
        final score = _score(seed, frame, x, y);
        if (score != null) _retainPeak(peaks, x, y, score);
      }
    }
    return peaks;
  }

  // Stable descending order: equal scores retain the original row-major order.
  void _retainPeak(List<_Peak> peaks, int x, int y, double score) {
    if (peaks.length == _peakCapacity) {
      if (score <= peaks.last.score) return;
      peaks.removeLast();
    }
    final position = peaks.indexWhere((peak) => score > peak.score);
    peaks.insert(position < 0 ? peaks.length : position, _Peak(x, y, score));
  }

  PreviewTemplateMatch _decide(_Peak best, List<_Peak> peaks) {
    final alternatives = peaks.where((other) => best.distance(other) > _peakSeparation);
    if (alternatives.isEmpty) return const PreviewTemplateMatch._failed(PreviewMatchStatus.ambiguous);
    final second = alternatives.map((peak) => peak.score).reduce(math.max);
    final margin = best.score - second;
    if (margin < _minMargin) return const PreviewTemplateMatch._failed(PreviewMatchStatus.ambiguous);
    return PreviewTemplateMatch._(
      PreviewMatchStatus.matched, Offset(best.x + 0.5, best.y + 0.5), best.score, margin,
    );
  }

  bool _onBoundary(_Peak best, PreviewTemplateSeed seed, PreviewLumaFrame frame) =>
      (best.x - seed.centre.$1).abs() == searchRadius ||
      (best.y - seed.centre.$2).abs() == searchRadius ||
      best.x == patchRadius || best.y == patchRadius ||
      best.x == frame.width - patchRadius - 1 || best.y == frame.height - patchRadius - 1;

  bool _fits(PreviewLumaFrame frame, int x, int y) =>
      x >= patchRadius && y >= patchRadius &&
      x < frame.width - patchRadius && y < frame.height - patchRadius;

  int _patchPixel(PreviewLumaFrame frame, int x, int y, int i) =>
      frame.at(x + i % _side - patchRadius, y + i ~/ _side - patchRadius);

  double? _score(PreviewTemplateSeed seed, PreviewLumaFrame frame, int x, int y) {
    var sum = 0;
    var squares = 0;
    var numerator = 0;
    for (var i = 0; i < _count; i++) {
      final value = _patchPixel(frame, x, y, i);
      sum += value;
      squares += value * value;
      numerator += seed._centredPixels[i] * value;
    }
    final variance = _count * squares - sum * sum;
    if (variance < _minVariance) return null;
    return (numerator / math.sqrt(seed._variance * variance)).clamp(-1.0, 1.0).toDouble();
  }
}

class _Peak {
  const _Peak(this.x, this.y, this.score);
  final int x;
  final int y;
  final double score;

  int distance(_Peak other) => math.max((x - other.x).abs(), (y - other.y).abs());
}
