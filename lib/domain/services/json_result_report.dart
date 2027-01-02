/// Read-only JSON payload shared by clipboard and native document export.
/// Each concrete report owns its versioned schema and provenance.
abstract interface class JsonResultReport {
  String toJson();
}
