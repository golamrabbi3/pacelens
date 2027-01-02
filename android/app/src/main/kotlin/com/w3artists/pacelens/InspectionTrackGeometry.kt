package com.w3artists.pacelens

/** Selected track dimensions with the same cardinal rotation as the preview.
 * This is metadata only, not the decoded crop, sample aspect or sensor raster.
 */
internal fun inspectionTrackSize(width: Int, height: Int, rotation: Int): PreviewSize {
    require(width > 0 && height > 0) { "Invalid selected video track dimensions." }
    return PreviewRotation(PreviewSize(width, height), rotation).upright
}
