import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/measurement_profile.dart';

final measurementProfileProvider =
    NotifierProvider<MeasurementProfileController, MeasurementProfile>(
      MeasurementProfileController.new,
    );

class MeasurementProfileController extends Notifier<MeasurementProfile> {
  @override
  MeasurementProfile build() =>
      MeasurementProfile.byId(MeasurementProfileId.automatic);

  void select(MeasurementProfileId id) {
    state = MeasurementProfile.byId(id);
  }

  void selectMode(MeasurementDetectionMode mode) {
    if (state.mode == mode) return;
    state = MeasurementProfile.forMode(mode).first;
  }
}
