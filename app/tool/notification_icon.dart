// Makes the small notification icon: Android needs a white shape on a transparent background.
//   dart run tool/notification_icon.dart
import 'dart:io';
import 'package:image/image.dart' as img;

void main() {
  final source = img.decodePng(File('assets/brand/icon.png').readAsBytesSync())!.convert(numChannels: 4);
  final corner = source.getPixel(0, 0);
  // transparent pixels are background; if the file has a white background instead, treat white as background
  bool isLogo(img.Pixel p) => corner.a < 10 ? p.a > 60 : p.r + p.g + p.b < 700;
  var left = source.width, top = source.height, right = 0, bottom = 0;
  final shape = img.Image(width: source.width, height: source.height, numChannels: 4);
  for (final p in source) {
    if (!isLogo(p)) continue;
    shape.setPixelRgba(p.x, p.y, 255, 255, 255, corner.a < 10 ? p.a.toInt() : 255);
    if (p.x < left) left = p.x;
    if (p.x > right) right = p.x;
    if (p.y < top) top = p.y;
    if (p.y > bottom) bottom = p.y;
  }
  final cut = img.copyCrop(shape, x: left, y: top, width: right - left + 1, height: bottom - top + 1);
  const sizes = {'mdpi': 24, 'hdpi': 36, 'xhdpi': 48, 'xxhdpi': 72, 'xxxhdpi': 96};
  for (final e in sizes.entries) {
    final inner = (e.value * 0.9).round();
    final wide = cut.width >= cut.height;
    final small = img.copyResize(cut,
        width: wide ? inner : null, height: wide ? null : inner, interpolation: img.Interpolation.average);
    final out = img.Image(width: e.value, height: e.value, numChannels: 4);
    img.compositeImage(out, small, dstX: (e.value - small.width) ~/ 2, dstY: (e.value - small.height) ~/ 2);
    final dir = Directory('android/app/src/main/res/drawable-${e.key}')..createSync(recursive: true);
    File('${dir.path}/ic_notification.png').writeAsBytesSync(img.encodePng(out));
  }
  stdout.writeln('corner alpha ${corner.a}, logo box ${cut.width}x${cut.height}');
}
