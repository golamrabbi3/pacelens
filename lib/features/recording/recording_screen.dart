import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../core/platform/ar_depth_platform.dart';
import '../../core/platform/camera_operation_queue.dart';
import '../../core/storage/storage_providers.dart';
import '../../domain/entities/ar_depth_capability.dart';
import '../../domain/entities/ar_depth_motion_sample.dart';
import '../../domain/entities/frame_timing.dart';
import '../../domain/entities/live_guide_result_record.dart';
import '../../domain/entities/speed_measurement_mode.dart';
import '../../domain/services/ar_depth_speed_estimator.dart';
import '../../domain/services/live_speed_detector.dart';
import '../../domain/services/motion_frame_pipeline.dart';
import '../../domain/services/open_cv_motion_tracker.dart';
import '../measurement/measurement_profile_controller.dart';
import 'live_guide_evidence_card.dart';
import 'live_guide_save_button.dart';

const _leftGuide = 0.27;
const _rightGuide = 0.73;

class RecordingScreen extends ConsumerStatefulWidget {
  const RecordingScreen({super.key});

  @override
  ConsumerState<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends ConsumerState<RecordingScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  final _cameraOperations = CameraOperationQueue();
  bool _foreground = true;
  bool _routeVisible = true;
  bool get _canUseCamera => mounted && _foreground && _routeVisible;
  Object? _error;
  late final TextEditingController _distanceController;
  final _testClock = Stopwatch();
  final _liveSpeedDetector = LiveSpeedDetector(
    leftGuide: _leftGuide,
    rightGuide: _rightGuide,
  );
  final _arDepthPlatform = MethodChannelArDepthPlatform();
  final _arDepthSpeedEstimator = ArDepthSpeedEstimator();
  final _motionPipeline = MotionFramePipeline(
    detect: const OpenCvMotionTracker().detect,
  );
  StreamSubscription<ArDepthMotionSample>? _arDepthSamples;
  Timer? _ticker;
  int _frameIndex = 0;
  SpeedMeasurementMode _mode = SpeedMeasurementMode.calibratedGuides;
  ArDepthCapability? _arDepthCapability;
  double? _lastMotionX;
  double? _speedKph;
  double? _arDepthConfidence;
  LiveGuideResultRecord? _completedGuideResult;
  Duration _elapsed = Duration.zero;
  String _status = 'Ready. No video will be saved.';
  bool _isInitializing = true;
  bool _isTesting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _distanceController = TextEditingController();
    _loadArDepthCapability();
    _openCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _foreground = false;
    _testClock.stop();
    _ticker?.cancel();
    _distanceController.dispose();
    unawaited(_cameraOperations.run(_closeCamera));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      unawaited(_openCamera());
    } else if (_foreground) {
      _foreground = false;
      unawaited(_suspendCamera());
    }
  }

  Future<void> _suspendCamera() {
    _testClock.stop();
    _ticker?.cancel();
    return _cameraOperations.run(_closeCamera);
  }

  Future<void> _closeCamera() async {
    await _stopMeasurement(resetStatus: false);
    final controller = _controller;
    _controller = null;
    if (mounted) setState(() => _isInitializing = true);
    await _disposeCamera(controller);
  }

  Future<void> _backToSetup() async {
    if (!_routeVisible) return;
    _routeVisible = false;
    await _suspendCamera();
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/setup');
    }
  }

  Future<void> _openImport() async {
    _routeVisible = false;
    await _suspendCamera();
    if (!mounted) return;
    try {
      await context.push('/import');
    } finally {
      _routeVisible = true;
      if (mounted) await _openCamera();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final isReady = controller?.value.isInitialized == true;
    final result = _completedGuideResult;
    final distance = double.tryParse(_distanceController.text);
    final supportsPreview = ref.watch(measurementProfileProvider).supportsLivePreview;
    final canStart = supportsPreview && (_mode == SpeedMeasurementMode.arDepth
        ? _arDepthCapability?.supported == true
        : isReady && (distance?.isFinite ?? false) && (distance ?? 0) > 0);
    return Scaffold(
      appBar: AppBar(title: const Text('Recording')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(
                color: Colors.black,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _CameraPreviewContent(
                      controller: controller,
                      error: _error,
                      isInitializing: _isInitializing,
                      isArDepthMode: _mode == SpeedMeasurementMode.arDepth,
                      onRetry: _openCamera,
                    ),
                    if (isReady)
                      _SpeedGuideOverlay(
                        motionX: _lastMotionX,
                        isTesting: _isTesting,
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (!supportsPreview)
            const Text('Selected tracker unavailable. Select Automatic in setup.'),
          _LiveSpeedTestCard(
            mode: _mode,
            arDepthCapability: _arDepthCapability,
            distanceController: _distanceController,
            canStart: canStart,
            isTesting: _isTesting,
            elapsed: _elapsed,
            speedKph: _speedKph,
            arDepthConfidence: _arDepthConfidence,
            status: _status,
            onModeChanged: _selectMode,
            onDistanceChanged: (_) => setState(() {}),
            onStart: _startLiveTest,
            onStop: () => _stopLiveTest(),
            onReset: _resetLiveTest,
          ),
          if (result != null) ...[
            LiveGuideEvidenceCard(measurement: result.measurement),
            LiveGuideSaveButton(
              key: ValueKey(result.id),
              record: result,
              onSave: _saveGuideResult,
            ),
          ],
          const SizedBox(height: 10),
          const Card(
            child: ListTile(
              dense: true,
              leading: Icon(Icons.info_outline),
              title: Text('Local live estimate'),
              subtitle: Text(
                'Experimental motion estimate using preview arrival timing, not sensor timestamps. Enter the measured distance between guide lines.',
              ),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const ValueKey('recordingBackToSetupButton'),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Back to camera setup'),
            onPressed: _backToSetup,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.video_file),
            label: const Text('Analyse existing video'),
            onPressed: _openImport,
          ),
        ],
      ),
    );
  }

  Future<void> _loadArDepthCapability() async {
    final capability = await _arDepthPlatform.checkCapability();
    if (!mounted) {
      return;
    }
    setState(() {
      _arDepthCapability = capability;
      if (_mode == SpeedMeasurementMode.arDepth && !capability.supported) {
        _status = 'AR depth unavailable: ${capability.reason}';
      }
    });
  }

  Future<void> _openCamera() => _cameraOperations.run(_initializeCamera);

  Future<void> _initializeCamera() async {
    if (!_canUseCamera || _controller != null ||
        _mode == SpeedMeasurementMode.arDepth) return;
    _showInitializing();
    CameraController? controller;
    try {
      controller = await _createCamera();
      if (_canUseCamera) {
        _publishCamera(controller);
      } else {
        await _disposeCamera(controller);
      }
    } catch (error) {
      await _disposeCamera(controller);
      _publishCameraError(error);
    }
  }

  void _showInitializing() {
    setState(() {
      _isInitializing = true;
      _error = null;
    });
  }

  Future<CameraController> _createCamera() async {
    final cameras = await availableCameras();
    final camera = _rearCamera(cameras);
    final controller = CameraController(
      camera, ResolutionPreset.medium, enableAudio: false,
    );
    try {
      await controller.initialize();
      await _stabilizeCameraForMotionTracking(controller);
      return controller;
    } catch (_) {
      await _disposeCamera(controller);
      rethrow;
    }
  }

  Future<void> _disposeCamera(CameraController? controller) async {
    try {
      await controller?.dispose();
    } catch (error) {
      _showCameraError(error);
    }
  }

  CameraDescription _rearCamera(List<CameraDescription> cameras) {
    for (final camera in cameras) {
      if (camera.lensDirection == CameraLensDirection.back) return camera;
    }
    throw CameraException('NO_REAR_CAMERA', 'No rear camera is available.');
  }

  void _publishCamera(CameraController controller) {
    setState(() {
      _controller = controller;
      _isInitializing = false;
      _error = null;
    });
  }

  void _publishCameraError(Object error) {
    if (!_canUseCamera) return;
    setState(() {
      _controller = null;
      _isInitializing = false;
      _isTesting = false;
      _error = error;
      _status = 'Camera is unavailable.';
    });
  }

  Future<void> _startLiveTest() => _cameraOperations.run(_startMeasurement);

  Future<void> _startMeasurement() async {
    if (!_canUseCamera || _isTesting ||
        !ref.read(measurementProfileProvider).supportsLivePreview) return;
    if (_mode == SpeedMeasurementMode.arDepth) {
      await _startArDepthTest();
      return;
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    await _stabilizeCameraForMotionTracking(controller);
    if (!_canUseCamera || _mode != SpeedMeasurementMode.calibratedGuides) return;
    _beginLiveMeasurement();
    await _startStream(controller);
  }

  void _beginLiveMeasurement() {
    _resetTrackingState();
    setState(() {
      _isTesting = true;
      _clearSpeedValues();
      _elapsed = Duration.zero;
      _status = 'Watching for a moving object at either guide line...';
    });
    _startClock();
  }

  void _startClock() {
    _testClock..reset()..start();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (_canUseCamera && _isTesting) {
        setState(() => _elapsed = _testClock.elapsed);
      }
    });
  }

  Future<void> _startStream(CameraController controller) async {
    try {
      await controller.startImageStream(_handleFrame);
    } catch (error) {
      _testClock.stop();
      _ticker?.cancel();
      if (!mounted) return;
      setState(() {
        _isTesting = false;
        _status = 'Could not start live frame analysis.';
      });
      _showCameraError(error);
    }
  }

  Future<void> _stabilizeCameraForMotionTracking(
    CameraController controller,
  ) async {
    if (!controller.value.isInitialized) {
      return;
    }
    await _tryCameraSetting(
      () => controller.setFocusPoint(const Offset(0.5, 0.5)),
    );
    await _tryCameraSetting(
      () => controller.setExposurePoint(const Offset(0.5, 0.5)),
    );
    await _tryCameraSetting(() => controller.setFocusMode(FocusMode.locked));
    await _tryCameraSetting(
      () => controller.setExposureMode(ExposureMode.locked),
    );
  }

  Future<void> _tryCameraSetting(Future<void> Function() setting) async {
    try {
      await setting();
    } on CameraException {
      // Some devices do not support locking focus or exposure.
    }
  }

  Future<void> _startArDepthTest() async {
    final capability =
        _arDepthCapability ?? await _arDepthPlatform.checkCapability();
    if (!_canUseCamera) return;
    if (!capability.supported) {
      setState(() {
        _arDepthCapability = capability;
        _status = 'AR depth unavailable: ${capability.reason}';
      });
      return;
    }

    _resetTrackingState();
    await _controller?.dispose();
    _controller = null;
    if (!_canUseCamera) return;
    _arDepthSamples = _arDepthPlatform.watchSamples().listen(
      _handleArDepthSample,
      onError: (Object error) {
        if (!mounted) {
          return;
        }
        setState(() {
          _status = 'AR depth sample error: $error';
          _isTesting = false;
        });
      },
    );
    setState(() {
      _isTesting = true;
      _isInitializing = false;
      _error = null;
      _clearSpeedValues();
      _elapsed = Duration.zero;
      _status = 'Starting experimental AR depth session...';
    });
    _testClock
      ..reset()
      ..start();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (mounted && _isTesting) {
        setState(() => _elapsed = _testClock.elapsed);
      }
    });
    try {
      await _arDepthPlatform.startSession();
      if (_canUseCamera) _setStatus('Watching AR world-position motion...');
    } catch (error) {
      _testClock.stop();
      _ticker?.cancel();
      await _arDepthSamples?.cancel();
      _arDepthSamples = null;
      if (!mounted) {
        return;
      }
      setState(() {
        _isTesting = false;
        _status = 'Could not start AR depth: $error';
      });
    }
  }

  Future<void> _stopLiveTest({bool resetStatus = true}) =>
      _cameraOperations.run(() => _stopMeasurement(resetStatus: resetStatus));

  Future<void> _stopMeasurement({required bool resetStatus}) async {
    _testClock.stop();
    _ticker?.cancel();
    final wasTesting = _isTesting;
    _isTesting = false;
    await _stopImageStream();
    await _stopArSession();
    if (!mounted) return;
    _publishStopped(resetStatus, wasTesting);
  }

  Future<void> _stopImageStream() async {
    final controller = _controller;
    if (controller?.value.isStreamingImages != true) return;
    try {
      await controller!.stopImageStream();
    } catch (error) {
      _showCameraError(error);
    }
  }

  Future<void> _stopArSession() async {
    try {
      await _arDepthSamples?.cancel();
      await _arDepthPlatform.stopSession();
    } catch (_) {
      // Best-effort cleanup when no native AR session is active.
    } finally {
      _arDepthSamples = null;
    }
  }

  void _publishStopped(bool resetStatus, bool wasTesting) {
    setState(() {
      if (!_hasSpeedResult) _elapsed = _testClock.elapsed;
      if (resetStatus && wasTesting && !_hasSpeedResult) {
        _status = 'Stopped before a valid speed was calculated.';
      }
    });
  }

  Future<void> _resetLiveTest() => _cameraOperations.run(_clearMeasurement);

  Future<void> _clearMeasurement() async {
    await _stopMeasurement(resetStatus: false);
    if (!mounted) return;
    _testClock.reset();
    _resetTrackingState();
    setState(() {
      _elapsed = Duration.zero;
      _clearSpeedValues();
      _status = 'Ready. No video will be saved.';
    });
  }

  void _resetTrackingState() {
    _motionPipeline.reset();
    _frameIndex = 0;
    _liveSpeedDetector.reset();
    _arDepthSpeedEstimator.reset();
    _lastMotionX = null;
  }

  void _clearSpeedValues() {
    _speedKph = null;
    _arDepthConfidence = null;
    _completedGuideResult = null;
  }

  bool get _hasSpeedResult => _speedKph != null;

  void _selectMode(Set<SpeedMeasurementMode> selection) {
    if (!_canUseCamera || _isTesting || selection.isEmpty) {
      return;
    }
    final mode = selection.first;
    setState(() {
      _mode = mode;
      _clearSpeedValues();
      _elapsed = Duration.zero;
      _status = switch (mode) {
        SpeedMeasurementMode.calibratedGuides =>
          'Calibrated mph uses the real guide-line distance.',
        SpeedMeasurementMode.arDepth =>
          _arDepthCapability?.supported == true
              ? 'AR depth mph is experimental and device-dependent.'
              : 'AR depth unavailable: ${_arDepthCapability?.reason ?? 'checking support...'}',
      };
    });
    if (mode == SpeedMeasurementMode.calibratedGuides) {
      unawaited(_openCamera());
    } else {
      unawaited(_suspendCamera());
    }
  }

  void _handleFrame(CameraImage image) {
    if (!_isTesting || !_canUseCamera ||
        _mode != SpeedMeasurementMode.calibratedGuides) return;
    final timing = _nextPreviewTiming();
    final motion = _detectMotion(image, timing);
    if (motion == null) {
      _resetMotionObservation(timing);
      return;
    }
    setState(() => _lastMotionX = motion.x);
    _handleCalibratedMotion(motion, timing);
  }

  FrameTiming _nextPreviewTiming() => FrameTiming(
    index: _frameIndex++,
    timestamp: _testClock.elapsed,
    source: FrameTimestampSource.previewArrival,
  );

  MotionSample? _detectMotion(CameraImage image, FrameTiming timing) {
    try {
      return _motionPipeline.observe(_sampleLuma(image), timing);
    } catch (error) {
      _motionPipeline.reset();
      _liveSpeedDetector.reset();
      setState(() {
        _isTesting = false;
        _status = 'Frame processing failed.';
      });
      _showCameraError(error);
      unawaited(_stopLiveTest(resetStatus: false));
      return null;
    }
  }

  void _resetMotionObservation(FrameTiming timing) {
    if (_lastMotionX != null) setState(() => _lastMotionX = null);
    _setStatusThrottled(
      _liveSpeedDetector.observeNoMotion(timing.timestamp).statusMessage,
    );
  }

  void _handleCalibratedMotion(MotionSample motion, FrameTiming timing) {
    final distanceMetres = double.tryParse(_distanceController.text);
    final update = _liveSpeedDetector.observeMotion(
      normalizedX: motion.x,
      coverage: motion.coverage,
      timestamp: timing.timestamp,
      timingSource: timing.source,
      distanceMetres: distanceMetres ?? 0,
    );
    if (update.shouldStop) {
      _publishGuideCompletion(update);
    } else {
      _publishGuideStatus(update);
    }
  }

  void _publishGuideStatus(LiveSpeedDetectionUpdate update) {
    if (update.state == LiveSpeedDetectionState.invalidDistance ||
        update.state == LiveSpeedDetectionState.tooMuchMotion ||
        update.state == LiveSpeedDetectionState.invalidMotion) {
      _setStatus(update.statusMessage);
    } else {
      _setStatusThrottled(update.statusMessage);
    }
  }

  void _publishGuideCompletion(LiveSpeedDetectionUpdate update) {
    setState(() {
      _completedGuideResult = _recordCompletedGuide(update);
      _speedKph = update.speedKph;
      _isTesting = false;
      _elapsed = update.elapsed;
      _status = update.statusMessage;
    });
    _testClock.stop();
    _ticker?.cancel();
    unawaited(_stopLiveTest(resetStatus: false));
  }

  LiveGuideResultRecord? _recordCompletedGuide(LiveSpeedDetectionUpdate update) =>
      LiveGuideResultRecord.completedPreview(
        id: const Uuid().v4(),
        createdAt: DateTime.now(),
        measurement: update.measurement,
      );

  Future<void> _saveGuideResult(LiveGuideResultRecord record) =>
      ref.read(appDatabaseProvider).liveGuideResults.save(record);

  void _handleArDepthSample(ArDepthMotionSample sample) {
    if (!_isTesting || !_canUseCamera) {
      return;
    }
    final update = _arDepthSpeedEstimator.observe(sample);
    setState(() {
      _arDepthConfidence = update.confidence;
      if (update.speedKph != null) {
        _speedKph = update.speedKph;
      }
      _status = update.statusMessage;
    });
  }

  void _setStatusThrottled(String status) {
    final elapsedMs = _testClock.elapsedMilliseconds;
    if (elapsedMs % 250 > 60 || _status == status) {
      return;
    }
    _setStatus(status);
  }

  void _setStatus(String status) {
    if (!mounted || _status == status) {
      return;
    }
    setState(() => _status = status);
  }

  void _showCameraError(Object error) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Camera error: $error')));
  }
}

class _LiveSpeedTestCard extends StatelessWidget {
  const _LiveSpeedTestCard({
    required this.mode,
    required this.arDepthCapability,
    required this.distanceController,
    required this.canStart,
    required this.isTesting,
    required this.elapsed,
    required this.speedKph,
    required this.arDepthConfidence,
    required this.status,
    required this.onModeChanged,
    required this.onDistanceChanged,
    required this.onStart,
    required this.onStop,
    required this.onReset,
  });

  final SpeedMeasurementMode mode;
  final ArDepthCapability? arDepthCapability;
  final TextEditingController distanceController;
  final bool canStart;
  final bool isTesting;
  final Duration elapsed;
  final double? speedKph;
  final double? arDepthConfidence;
  final String status;
  final ValueChanged<Set<SpeedMeasurementMode>> onModeChanged;
  final ValueChanged<String> onDistanceChanged;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final speed = speedKph;
    final arDepthSupported = arDepthCapability?.supported == true;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.speed),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Live speed test',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<SpeedMeasurementMode>(
                segments: [
                  for (final value in SpeedMeasurementMode.values)
                    ButtonSegment<SpeedMeasurementMode>(
                      value: value,
                      enabled:
                          !isTesting &&
                          (value != SpeedMeasurementMode.arDepth ||
                              arDepthSupported),
                      label: Text(value.label),
                    ),
                ],
                selected: {mode},
                onSelectionChanged: isTesting ? null : onModeChanged,
              ),
            ),
            if (mode == SpeedMeasurementMode.calibratedGuides) ...[
              const SizedBox(height: 8),
              TextField(
                controller: distanceController,
                enabled: !isTesting,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Real distance between guide lines in metres',
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onChanged: onDistanceChanged,
              ),
            ],
            if (mode == SpeedMeasurementMode.arDepth) ...[
              const SizedBox(height: 8),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  arDepthSupported ? Icons.view_in_ar : Icons.block,
                ),
                title: const Text('Experimental AR depth'),
                subtitle: Text(
                  arDepthCapability?.reason ??
                      'Checking AR depth support on this device...',
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  icon: Icon(isTesting ? Icons.stop : Icons.play_arrow),
                  label: Text(isTesting ? 'Stop test' : 'Start speed test'),
                  onPressed: isTesting ? onStop : (canStart ? onStart : null),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reset'),
                  onPressed: onReset,
                ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final metrics = _metricsForMode(
                  mode: mode,
                  elapsed: elapsed,
                  speedKph: speed,
                  arDepthConfidence: arDepthConfidence,
                );
                return Row(
                  children: [
                    for (final metric in metrics) ...[
                      Expanded(child: metric),
                      if (metric != metrics.last) const SizedBox(width: 8),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Text(status),
          ],
        ),
      ),
    );
  }
}

List<_SpeedMetric> _metricsForMode({
  required SpeedMeasurementMode mode,
  required Duration elapsed,
  required double? speedKph,
  required double? arDepthConfidence,
}) {
  return switch (mode) {
    SpeedMeasurementMode.calibratedGuides => [
      _SpeedMetric(label: 'Time', value: _formatElapsed(elapsed)),
      _SpeedMetric(
        label: 'km/h',
        value: speedKph == null
            ? '-- km/h'
            : '${speedKph.toStringAsFixed(1)} km/h',
      ),
      _SpeedMetric(
        label: 'mph',
        value: speedKph == null
            ? '-- mph'
            : '${(speedKph / 1.609344).toStringAsFixed(1)} mph',
      ),
    ],
    SpeedMeasurementMode.arDepth => [
      _SpeedMetric(label: 'Time', value: _formatElapsed(elapsed)),
      _SpeedMetric(
        label: 'mph',
        value: speedKph == null
            ? '-- mph'
            : '${(speedKph / 1.609344).toStringAsFixed(1)} mph',
      ),
      _SpeedMetric(
        label: 'Confidence',
        value: arDepthConfidence == null
            ? '--'
            : '${(arDepthConfidence * 100).toStringAsFixed(0)}%',
      ),
    ],
  };
}

class _SpeedMetric extends StatelessWidget {
  const _SpeedMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpeedGuideOverlay extends StatelessWidget {
  const _SpeedGuideOverlay({required this.motionX, required this.isTesting});

  final double? motionX;
  final bool isTesting;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _SpeedGuidePainter(
          motionX: motionX,
          isTesting: isTesting,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

class _SpeedGuidePainter extends CustomPainter {
  const _SpeedGuidePainter({
    required this.motionX,
    required this.isTesting,
    required this.color,
  });

  final double? motionX;
  final bool isTesting;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final guidePaint = Paint()
      ..color = color
      ..strokeWidth = 3;
    final labelPaint = Paint()..color = Colors.black.withValues(alpha: 0.45);
    for (final x in [_leftGuide * size.width, _rightGuide * size.width]) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), guidePaint);
      canvas.drawRect(Rect.fromLTWH(x - 18, 8, 36, 24), labelPaint);
    }
    final motion = motionX;
    if (isTesting && motion != null) {
      canvas.drawCircle(
        Offset(motion * size.width, size.height / 2),
        9,
        Paint()..color = Colors.redAccent,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpeedGuidePainter oldDelegate) {
    return oldDelegate.motionX != motionX ||
        oldDelegate.isTesting != isTesting ||
        oldDelegate.color != color;
  }
}

class _CameraPreviewContent extends StatelessWidget {
  const _CameraPreviewContent({
    required this.controller,
    required this.error,
    required this.isInitializing,
    required this.isArDepthMode,
    required this.onRetry,
  });

  final CameraController? controller;
  final Object? error;
  final bool isInitializing;
  final bool isArDepthMode;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final controller = this.controller;
    if (isArDepthMode) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'AR depth mode uses the native AR camera session when supported.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (controller != null && controller.value.isInitialized) {
      return Center(
        child: AspectRatio(
          aspectRatio: _effectivePreviewAspectRatio(controller),
          child: CameraPreview(controller),
        ),
      );
    }
    if (isInitializing) {
      return const Center(child: CircularProgressIndicator());
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography, size: 40),
            const SizedBox(height: 12),
            Text(
              error == null ? 'Camera is unavailable.' : 'Camera error: $error',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

MotionFrame? _sampleLuma(CameraImage image) {
  if (image.planes.isEmpty || image.width <= 0 || image.height <= 0) {
    return null;
  }
  final width = image.width;
  final height = image.height;
  final step = math.max(3, math.min(width ~/ 160, height ~/ 90));
  final gridWidth = width ~/ step;
  final gridHeight = height ~/ step;
  if (gridWidth <= 0 || gridHeight <= 0) {
    return null;
  }
  final values = Uint8List(gridWidth * gridHeight);
  final plane = image.planes.first;
  final bytes = plane.bytes;
  var index = 0;
  for (var gy = 0; gy < gridHeight; gy++) {
    final y = gy * step;
    for (var gx = 0; gx < gridWidth; gx++) {
      final x = gx * step;
      values[index++] = _luminanceAt(image, bytes, plane.bytesPerRow, x, y);
    }
  }
  return MotionFrame(
    width: width,
    height: height,
    gridWidth: gridWidth,
    gridHeight: gridHeight,
    step: step,
    values: values,
  );
}

int _luminanceAt(
  CameraImage image,
  Uint8List bytes,
  int bytesPerRow,
  int x,
  int y,
) {
  if (image.format.group == ImageFormatGroup.bgra8888) {
    final offset = y * bytesPerRow + x * 4;
    if (offset + 2 >= bytes.length) {
      return 0;
    }
    final b = bytes[offset];
    final g = bytes[offset + 1];
    final r = bytes[offset + 2];
    return (0.299 * r + 0.587 * g + 0.114 * b).round();
  }
  final offset = y * bytesPerRow + x;
  if (offset >= bytes.length) {
    return 0;
  }
  return bytes[offset];
}

double _effectivePreviewAspectRatio(CameraController controller) {
  final orientation = _effectivePreviewOrientation(controller);
  final isLandscape =
      orientation == DeviceOrientation.landscapeLeft ||
      orientation == DeviceOrientation.landscapeRight;
  return isLandscape
      ? controller.value.aspectRatio
      : 1 / controller.value.aspectRatio;
}

DeviceOrientation _effectivePreviewOrientation(CameraController controller) {
  return controller.value.isRecordingVideo
      ? controller.value.recordingOrientation!
      : (controller.value.previewPauseOrientation ??
            controller.value.lockedCaptureOrientation ??
            controller.value.deviceOrientation);
}

String _formatElapsed(Duration elapsed) {
  final seconds = elapsed.inMilliseconds / Duration.millisecondsPerSecond;
  return '${seconds.toStringAsFixed(2)} s';
}
