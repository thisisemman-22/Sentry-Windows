import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;

/// Source of JPEG frames for registration. Implementations must keep frames
/// in memory only.
abstract class FrameGrabber {
  /// Returns one JPEG frame, or `null` if no usable frame is available right
  /// now (camera initialising, blank preview…).
  Future<Uint8List?> grabJpeg();
}

/// Grabs frames by snapshotting the live camera preview in memory.
///
/// `camera_windows` has no in-memory frame stream and its `takePicture()`
/// writes a JPEG into the user's Pictures folder, which the privacy rules
/// forbid. Instead the [RepaintBoundary] that wraps *only* the camera preview
/// (no overlays) is rasterised to RGBA in memory and JPEG-encoded in a
/// background isolate. Nothing is written to disk.
class PreviewFrameGrabber implements FrameGrabber {
  final GlobalKey boundaryKey;

  /// Native preview width in physical pixels (e.g. the camera's preview size);
  /// snapshots are rasterised at roughly this width.
  final double Function() targetWidth;

  /// Returns false while the camera is (re)initialising.
  final bool Function() isReady;
  final int quality;

  PreviewFrameGrabber({
    required this.boundaryKey,
    required this.targetWidth,
    required this.isReady,
    this.quality = 85,
  });

  @override
  Future<Uint8List?> grabJpeg() async {
    if (!isReady()) return null;
    final ro = boundaryKey.currentContext?.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) {
      return null;
    }
    final ratio = (targetWidth() / ro.size.width).clamp(0.25, 4.0);
    final ui.Image image = await ro.toImage(pixelRatio: ratio);
    final int w = image.width, h = image.height;
    final ByteData? rgba;
    try {
      rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      image.dispose();
    }
    if (rgba == null) return null;
    final q = quality;
    final pixels = rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes);
    return Isolate.run(() => encodeRgbaToJpeg(pixels, w, h, q));
  }
}

/// Encodes tightly packed RGBA pixels to JPEG. Returns `null` for an all-black
/// frame (e.g. a preview texture that could not be rasterised), so blank
/// frames are never uploaded.
Uint8List? encodeRgbaToJpeg(Uint8List rgba, int width, int height, int quality) {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return null;
  }
  if (isBlankRgba(rgba)) return null;
  final frame = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.encodeJpg(frame, quality: quality);
}

/// Sparse check for an all-black frame.
bool isBlankRgba(Uint8List rgba, {int threshold = 10}) {
  final pixels = rgba.length ~/ 4;
  if (pixels == 0) return true;
  final step = (pixels ~/ 2000).clamp(1, pixels);
  for (var i = 0; i < pixels; i += step) {
    final o = i * 4;
    if (rgba[o] > threshold || rgba[o + 1] > threshold || rgba[o + 2] > threshold) {
      return false;
    }
  }
  return true;
}
