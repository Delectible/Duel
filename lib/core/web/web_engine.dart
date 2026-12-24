import 'package:flutter/foundation.dart';

/// Flutter's older drawing for browsers (Safari and Firefox get it; Chrome
/// and its relatives the WebAssembly one). It draws on the page's own
/// thread, and `toImageSync` there draws on a second, hidden canvas and
/// copies every pixel back: each one stops everything, and none of its
/// shaders serve the canvas you see. So in it pictures are drawn as they
/// are, never made into images first.
const bool plainWebEngine = kIsWeb && !bool.fromEnvironment('dart.tool.dart2wasm');
