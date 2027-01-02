Map<String, Object?> iosCaptureEvidenceFixture({bool dropped = false, int version = 1}) => {
  'version': version,
  'source': 'avFoundationDeliveredSamplePts',
  'delivered': <String, Object?>{
    'count': 3,
    'validCount': 3,
    'rejectedCount': 0,
    'dropNotifications': dropped ? 1 : 0,
    'invalidIntervals': 0,
    'adjacentIntervals': dropped ? 1 : 2,
    'firstPts': [10, 1],
    'lastPts': [1203, 120],
    'minimumInterval': dropped ? [2, 120] : [1, 120],
    'maximumInterval': [2, 120],
    if (!dropped) 'continuousElapsed': [3, 120],
  },
  'writer': <String, Object?>{
    'acceptedCount': 3,
    if (version == 2) 'acceptedPts': [[1200, 120], [1201, 120], [1203, 120]],
    'firstPts': [1200, 120],
    'lastPts': [1203, 120],
  },
  'encoded': <String, Object?>{
    'sampleCount': 3,
    'width': 16,
    'height': 8,
    'fileBytes': 100,
    'firstPts': [0, 1],
    'lastPts': [3, 120],
    'duration': [4, 120],
  },
};

Map<String, Object?> iosRecordingFixture() => {
  'platform': 'ios',
  'uri': 'file:///private/test-owned.mp4',
  'width': 16,
  'height': 8,
  'durationUs': 33333,
  'iosCaptureEvidence': iosCaptureEvidenceFixture(),
};
