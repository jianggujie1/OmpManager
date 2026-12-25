/// Extracts URLs, file paths and image paths from assistant markdown so the
/// phone UI can render them as dedicated cards/chips/thumbnails.
class RichContent {
  final List<String> urls;
  final List<String> files;
  final List<String> imagePaths;

  const RichContent({
    required this.urls,
    required this.files,
    required this.imagePaths,
  });

  bool get isEmpty => urls.isEmpty && files.isEmpty && imagePaths.isEmpty;
}

const Set<String> _imageExtensions = {
  'png',
  'jpg',
  'jpeg',
  'webp',
  'gif',
  'bmp',
};

bool isImagePath(String value) {
  final clean = value.split('?').first.split('#').first;
  final dot = clean.lastIndexOf('.');
  if (dot < 0 || dot == clean.length - 1) return false;
  return _imageExtensions.contains(clean.substring(dot + 1).toLowerCase());
}

bool isHttpUrl(String value) {
  final lower = value.toLowerCase();
  return lower.startsWith('http://') || lower.startsWith('https://');
}

final RegExp _markdownImage = RegExp(r'!\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)');
final RegExp _markdownLink = RegExp(r'\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)');
final RegExp _url = RegExp(r'https?://[^\s<>()\[\]{}"`]+');
final RegExp _path = RegExp(
  r'(?<![\w/:])((?:~|\.\.?)?\/[A-Za-z0-9_.\-/]+\.[A-Za-z][A-Za-z0-9]{0,7}|(?:[A-Za-z0-9_.-]+\/)+[A-Za-z0-9_.-]+\.[A-Za-z][A-Za-z0-9]{0,7})(?![\w/])',
);
final RegExp _fencedCode = RegExp(r'```[\s\S]*?```', multiLine: true);

const String _trailingPunctuation =
    ".,;:!?)]}'\"" "\u3001\uFF0C\u3002\uFF1B\uFF1A\uFF01\uFF1F\uFF09\u3011\u300D\u300F\u300B\u201D\u2019";

String _trimTrailingPunctuation(String value) {
  var result = value;
  while (result.isNotEmpty) {
    final char = result[result.length - 1];
    if (!_trailingPunctuation.contains(char)) break;
    // Keep balanced parentheses inside URLs (e.g. Wikipedia).
    if (char == ')' && '('.allMatches(result).length >= ')'.allMatches(result).length) {
      break;
    }
    result = result.substring(0, result.length - 1);
  }
  return result;
}

void _addUnique(List<String> list, String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return;
  if (list.contains(trimmed)) return;
  if (list.length >= 12) return;
  list.add(trimmed);
}

RichContent extractRichContent(String content) {
  final urls = <String>[];
  final files = <String>[];
  final imagePaths = <String>[];

  final withoutFences = content.replaceAll(_fencedCode, '');

  // Markdown images render inline via MarkdownBody's image builder (including local
  // host images served through the bridge), so strip them before scanning for
  // duplicate URLs/paths.
  final withoutInlineImages = withoutFences.replaceAll(_markdownImage, '');
  for (final match in _markdownImage.allMatches(withoutFences)) {
    final target = match.group(1)!.trim();
    if (isHttpUrl(target) || target.startsWith('data:') || isImagePath(target)) continue;
    _addUnique(files, target);
  }

  // Markdown links: http(s) -> url cards, local path -> file cards.
  for (final match in _markdownLink.allMatches(withoutInlineImages)) {
    final target = match.group(1)!.trim();
    if (isHttpUrl(target)) {
      _addUnique(urls, _trimTrailingPunctuation(target));
    } else if (target.startsWith('#') ||
        target.startsWith('mailto:') ||
        target.startsWith('tel:')) {
      continue;
    } else if (isImagePath(target)) {
      _addUnique(imagePaths, target);
    } else {
      _addUnique(files, target);
    }
  }

  // Bare URLs in prose.
  for (final match in _url.allMatches(withoutInlineImages)) {
    final value = _trimTrailingPunctuation(match.group(0)!);
    if (value.length > 8) _addUnique(urls, value);
  }

  // Bare file/image paths (absolute, ~/, ./, ../ or multi-segment relative).
  for (final match in _path.allMatches(withoutInlineImages)) {
    final value = match.group(1)!.trim();
    if (value.startsWith('http') || value.contains('://')) continue;
    if (isImagePath(value)) {
      _addUnique(imagePaths, value);
    } else {
      _addUnique(files, value);
    }
  }

  // Remove URLs that are actually image urls already inline; keep as URLs otherwise.
  return RichContent(urls: urls, files: files, imagePaths: imagePaths);
}
