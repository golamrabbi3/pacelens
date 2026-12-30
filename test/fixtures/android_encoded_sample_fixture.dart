import 'package:pacelens/domain/entities/android_encoded_sample_inspection.dart';

const androidEncodedSampleMap = <String, Object?>{
  'source': 'mediaExtractorCompressedSamplePtsUs',
  'sampleCount': 3,
  'minimumPtsUs': 0,
  'maximumPtsUs': 25000,
  'nonIncreasingTransitions': 1,
};

AndroidEncodedSampleInspection androidEncodedSampleFixture() =>
    AndroidEncodedSampleInspection.fromMap(
      androidEncodedSampleMap,
      duration: const Duration(microseconds: 33333),
    );
