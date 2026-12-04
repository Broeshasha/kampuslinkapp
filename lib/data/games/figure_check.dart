/// Founder rule (games): a figure goes into a game question only when it
/// stays readable on a 360x640 phone; the others stay in the lessons.
///
/// SVG: with viewBox width W and height H, the figure is drawn 328 dp wide
/// (360 dp minus the side margins), so it is readable when
///   (a) every font-size of its text, times 328/W, is >= 10 dp, and
///   (b) its drawn height H * 328/W is <= 300 dp (room left for the
///       question and the options on 640 dp).
/// Raster (png / webp / jpeg): width >= 600 px and height/width <= 0.92.
/// A figure that cannot be measured is NOT readable.
library;

const figureDrawWidth = 328.0;
const figureMinFont = 10.0;
const figureMaxHeight = 300.0;
const rasterMinWidth = 600;
const rasterMaxRatio = 0.92;

final _viewBox = RegExp(r'''viewBox\s*=\s*["']\s*([-\d.eE]+)[\s,]+([-\d.eE]+)[\s,]+([\d.eE]+)[\s,]+([\d.eE]+)\s*["']''');
final _svgTag = RegExp(r'<svg\b[^>]*>', caseSensitive: false);
final _attrW = RegExp(r'''\bwidth\s*=\s*["']\s*([\d.]+)\s*(px)?\s*["']''');
final _attrH = RegExp(r'''\bheight\s*=\s*["']\s*([\d.]+)\s*(px)?\s*["']''');
final _fontSize = RegExp(r'''font-size\s*(?:=\s*["']|:)\s*([\d.]+)\s*(px)?''');
final _fontOther = RegExp(r'''font-size\s*(?:=\s*["']|:)\s*[\d.]*\s*(em|rem|%|pt|small|large|medium|x-|xx-|smaller|larger)''');
final _text = RegExp(r'<(text|tspan|textPath)\b', caseSensitive: false);
final _fontShorthand = RegExp(r'''\bfont\s*(?:=\s*["']|:)''');

double? _num(String? s) => s == null ? null : double.tryParse(s);

/// (width, height) of an SVG's user space: the viewBox, else the root
/// width/height in px. null = cannot be measured.
({double w, double h})? svgSize(String svg) {
  final vb = _viewBox.firstMatch(svg);
  if (vb != null) {
    final w = _num(vb.group(3)), h = _num(vb.group(4));
    if (w != null && h != null && w > 0 && h > 0) return (w: w, h: h);
    return null;
  }
  final root = _svgTag.firstMatch(svg)?.group(0);
  if (root == null) return null;
  final w = _num(_attrW.firstMatch(root)?.group(1));
  final h = _num(_attrH.firstMatch(root)?.group(1));
  if (w == null || h == null || w <= 0 || h <= 0) return null;
  return (w: w, h: h);
}

/// Is an SVG string readable on a 360x640 phone (rules above)?
bool svgReadable(String svg) {
  if (svg.trim().isEmpty) return false;
  final size = svgSize(svg);
  if (size == null) return false;
  final scale = figureDrawWidth / size.w;
  if (size.h * scale > figureMaxHeight) return false;
  final hasText = _text.hasMatch(svg);
  // relative or keyword sizes, or the `font` shorthand: cannot be measured
  if (_fontOther.hasMatch(svg) || (hasText && _fontShorthand.hasMatch(svg))) return false;
  final sizes = [for (final m in _fontSize.allMatches(svg)) ?_num(m.group(1))];
  if (hasText && sizes.isEmpty) return false; // text without a size: not measurable
  return sizes.every((fs) => fs * scale >= figureMinFont);
}

/// Is a raster image of [width] x [height] px readable?
bool rasterReadable(num? width, num? height) {
  if (width == null || height == null || width <= 0 || height <= 0) return false;
  return width >= rasterMinWidth && height / width <= rasterMaxRatio;
}

num? _n(Object? v) => v is num ? v : num.tryParse('${v ?? ''}');

/// A figure as the app stores it ({asset: {type, svg | width/height},
/// caption?}, see lib/data/lessons/figures.dart). Any other shape: false.
bool figureReadable(Map<String, dynamic>? figure) {
  if (figure == null) return false;
  final asset = figure['asset'];
  if (asset is! Map) {
    final svg = figure['svg'];
    return svg is String && svgReadable(svg);
  }
  final type = '${asset['type'] ?? (asset['svg'] != null ? 'svg' : '')}'.toLowerCase();
  if (type == 'svg') {
    final svg = asset['svg'];
    return svg is String && svgReadable(svg);
  }
  if (const {'png', 'webp', 'jpeg', 'jpg'}.contains(type)) {
    return rasterReadable(_n(asset['width']), _n(asset['height']));
  }
  return false;
}

/// Height (dp) of a readable SVG figure drawn [width] dp wide (null when
/// it cannot be measured).
double? figureHeightAt(Map<String, dynamic>? figure, double width) {
  final asset = figure?['asset'];
  final svg = asset is Map ? asset['svg'] : figure?['svg'];
  if (svg is! String) return null;
  final size = svgSize(svg);
  return size == null ? null : size.h * width / size.w;
}
