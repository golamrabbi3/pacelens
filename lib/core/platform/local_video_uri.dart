/// Preview supports local MOV/MP4/M4V files, not network or content URIs.
bool isLocalPreviewVideo(Uri uri) =>
    uri.scheme == 'file' &&
    uri.host.isEmpty &&
    uri.path.startsWith('/') &&
    !uri.hasQuery &&
    !uri.hasFragment &&
    RegExp(r'\.(mov|mp4|m4v)$', caseSensitive: false).hasMatch(uri.path);
