import CoreMedia
import Foundation

enum IOSCaptureEnvelopeError: Error, Equatable {
  case mismatchedGeometry, invalidURI, invalidDuration
}

/// A compact stopRecording response matching the Dart parser. Only an owner
/// may supply a reconciled staged clip; this does not import arbitrary URLs.
enum IOSCaptureRecordingEnvelope {
  static func make(_ clip: IOSOwnedStagedCapture, request: IOSFixedCaptureRequest) throws -> [String: Any] {
    let file = clip.fileEvidence
    guard file.width == request.width, file.height == request.height else {
      throw IOSCaptureEnvelopeError.mismatchedGeometry
    }
    let uri = try localURI(clip.capture.video.url)
    let duration = try VideoInspectionTime.microseconds(file.duration)
    guard duration > 0 else { throw IOSCaptureEnvelopeError.invalidDuration }
    let evidence = try IOSCaptureEvidence(clip)
    return payload(uri, duration: duration, request: request, evidence: evidence)
  }

  private static func localURI(_ url: URL) throws -> String {
    let uri = url.absoluteString
    guard url.isFileURL, url.pathExtension.lowercased() == "mp4",
      (try? LocalVideoAsset.url(uri)) == url else {
      throw IOSCaptureEnvelopeError.invalidURI
    }
    return uri
  }

  private static func payload(_ uri: String, duration: Int64,
    request: IOSFixedCaptureRequest, evidence: IOSCaptureEvidence
  ) -> [String: Any] {
    let dimensions = CMVideoDimensions(width: Int32(request.width), height: Int32(request.height))
    let profile = IOSCaptureCatalog.payload(cameraId: request.cameraId, dimensions: dimensions,
      minimum: Double(request.fps), maximum: Double(request.fps), formatId: request.formatId)
    return ["platform": "ios", "uri": uri, "width": request.width, "height": request.height,
      "durationUs": duration, "cameraProfile": profile, "iosCaptureEvidence": evidence.payload]
  }
}
