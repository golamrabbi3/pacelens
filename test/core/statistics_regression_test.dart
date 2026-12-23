import 'package:flutter_test/flutter_test.dart';
import 'package:pacelens/core/math/statistics.dart';

void main() {
  test('negative slope has zero residual for perfect reverse motion', () {
    final residual = Statistics.residualRootMeanSquare(
      x: [0, 1, 2], y: [8, 4, 0], slope: -4,
    );
    expect(residual, closeTo(0, 1e-9));
  });

  test('residual uses the fitted intercept rather than first point', () {
    final residual = Statistics.residualRootMeanSquare(
      x: [0, 1, 2], y: [2, 2, 6], slope: 2,
    );
    expect(residual, closeTo(0.942809, 1e-6));
  });
}
