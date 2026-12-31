import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/domain/models/content_languages.dart';

/// Which language a slip prints in (receipt-omits-line-options): the
/// business's, not the screen's, whenever the business has said.
void main() {
  test('a menu written in one language prints in it', () {
    expect(
      receiptLanguageFor(content: ContentLanguages.arabic, defaultLanguage: 'en'),
      'ar',
    );
    expect(
      receiptLanguageFor(content: ContentLanguages.english, defaultLanguage: 'ar'),
      'en',
    );
  });

  test('a bilingual menu prints in the preferred language', () {
    expect(
      receiptLanguageFor(content: ContentLanguages.both, defaultLanguage: 'ar'),
      'ar',
    );
    expect(
      receiptLanguageFor(content: ContentLanguages.both, defaultLanguage: 'en'),
      'en',
    );
  });

  test('a bilingual menu with no preference follows the screen', () {
    expect(
      receiptLanguageFor(content: ContentLanguages.both, defaultLanguage: null),
      isNull,
    );
    expect(
      receiptLanguageFor(content: ContentLanguages.both, defaultLanguage: 'fr'),
      isNull,
    );
  });

  group('receiptStringsForPrint', () {
    test('waits for the language and gives its strings', () async {
      final strings = await receiptStringsForPrint(
        Future.delayed(const Duration(milliseconds: 5), () => 'ar'),
      );
      expect(strings?.languageCode, 'ar');
    });

    test('no language, or a failed read, is null: the screen\'s', () async {
      expect(await receiptStringsForPrint(Future.value(null)), isNull);
      expect(
        await receiptStringsForPrint(Future.error(StateError('no database'))),
        isNull,
      );
    });
  });
}
