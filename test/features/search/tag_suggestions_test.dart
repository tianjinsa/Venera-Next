import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/features/comic_source/comic_source.dart';
import 'package:venera_next/features/search/search_page.dart';
import 'package:venera_next/foundation/appdata.dart';
import 'package:venera_next/foundation/extensions.dart';
import 'package:venera_next/foundation/global_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'both suggestion limits retain the ordered matches across dictionary reloads',
    () async {
      final previous = appdata.settings['language'];
      addTearDown(() async {
        appdata.settings['language'] = previous;
        await TagsTranslation.readData();
      });
      final cache = TagSuggestionCache();
      for (final language in ['zh-CN', 'zh-TW']) {
        appdata.settings['language'] = language;
        await TagsTranslation.readData();
        final dictionaries = {
          TranslationType.female: TagsTranslation.femaleTags,
          TranslationType.male: TagsTranslation.maleTags,
          TranslationType.parody: TagsTranslation.parodyTags,
          TranslationType.character: TagsTranslation.characterTranslations,
          TranslationType.other: TagsTranslation.otherTags,
          TranslationType.mixed: TagsTranslation.mixedTags,
          TranslationType.language: TagsTranslation.languageTranslations,
          TranslationType.artist: TagsTranslation.artistTags,
          TranslationType.group: TagsTranslation.groupTags,
          TranslationType.cosplayer: TagsTranslation.cosplayerTags,
        };
        for (final input in [
          'schoolgirl',
          '',
          ' \t',
          'name ',
          'a',
          'ar',
          'art',
          'artist',
          'arti',
          'a',
          'other words artist1',
          'big breasts',
          '女',
          '女主',
          '女主角',
          '女主',
          '女',
          '無對應~',
          'https://example.org/42',
          '12345',
          'schoolgirl',
        ]) {
          for (final limit in [101, 201]) {
            final special = switch (input) {
              'https://example.org/42' => '**URL**',
              '12345' => '**source**',
              _ => null,
            };
            final result = <Pair<String, TranslationType>>[
              if (special != null) Pair(special, TranslationType.other),
            ];
            final expected = [
              for (final item in result) (item.left, item.right),
            ];
            final word = input.split(' ').last;
            for (final dictionary in dictionaries.entries) {
              for (final entry in dictionary.value.entries) {
                if (expected.length == limit) break;
                if (word.removeAllBlank.isNotEmpty &&
                    (entry.key.startsWith(word) ||
                        entry.key.split(' ').last.startsWith(word) ||
                        entry.value.contains(word))) {
                  expected.add((entry.key, dictionary.key));
                }
              }
            }
            appendTagSuggestions(input, result, limit: limit, cache: cache);
            expect(
              [for (final item in result) (item.left, item.right)],
              expected,
              reason: '$language/$input/$limit',
            );
            if (input == 'a') expect(result.length, limit);
            if (input == '女') expect(result, isNotEmpty);
          }
        }
      }
    },
  );
}
