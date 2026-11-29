import 'package:venera_next/foundation/translations.dart';

const _labels = {
  'galleryRightToLeft': 'Page turn (Right to Left)',
  'galleryLeftToRight': 'Page turn (Left to Right)',
  'galleryTopToBottom': 'Page turn (Top to Bottom)',
  'continuousTopToBottom': 'Continuous (Top to Bottom)',
  'waterfallTopToBottom': 'Waterfall (Top to Bottom)',
  'continuousLeftToRight': 'Continuous (Left to Right)',
  'continuousRightToLeft': 'Continuous (Right to Left)',
};

String readerModeLabel(String key) => _labels[key]?.tl ?? key;

Map<String, String> get readerModeLabels => {
  for (final entry in _labels.entries) entry.key: entry.value.tl,
};
