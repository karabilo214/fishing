import 'dart:convert';

import 'package:fishtactix/features/legal/domain/data_sources.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data_sources_fixture.dart';

void main() {
  test('preserves source notices, translations, dates and HTTPS links', () {
    final sources = DataSources.fromJson(jsonEncode(sourcesFixture()));
    expect(sources.updatedAt, DateTime(2026, 12, 3));
    expect(sources.introduction.forLanguage('uk'), 'Introduction-uk');
    expect(sources.introduction.forLanguage('fr'), 'Introduction-en');
    final section = sources.sections.single;
    expect(section.title.forLanguage('ru'), 'Weather-ru');
    final entry = section.entries.single;
    expect(entry.name, 'MET Norway');
    expect(entry.description.forLanguage('de'), 'Description-de');
    expect(entry.status.forLanguage('en'), 'Status-en');
    expect(entry.links.single.url, Uri.parse('https://example.org/licence'));
    expect(sources.sections.clear, throwsUnsupportedError);
  });

  test('rejects missing translations and invalid calendar dates', () {
    final missingLanguage = sourcesFixture();
    (missingLanguage['introduction']! as Map<String, Object?>).remove('uk');
    expect(
      () => DataSources.fromJson(jsonEncode(missingLanguage)),
      throwsFormatException,
    );
    for (final date in ['2026-02-30', '2026-12-03T12:00:00Z', 'yesterday']) {
      expect(
        () => DataSources.fromJson(
          jsonEncode(sourcesFixture()..['updated_at'] = date),
        ),
        throwsFormatException,
      );
    }
  });

  test('rejects non-HTTPS, relative and credential-bearing links', () {
    for (final url in [
      'http://example.org/',
      'javascript:alert(1)',
      '/sources',
      'https://user:password@example.org/',
      'https:',
    ]) {
      final fixture = sourcesFixture();
      fixtureEntry(fixture)['links'] = [
        {'label': 'Licence', 'url': url},
      ];
      expect(
        () => DataSources.fromJson(jsonEncode(fixture)),
        throwsFormatException,
        reason: url,
      );
    }
  });

  test(
    'rejects duplicate identities instead of displaying ambiguous notices',
    () {
      final sections = sourcesFixture();
      (sections['sections']! as List<Object?>).add(fixtureSection(sections));
      expect(
        () => DataSources.fromJson(jsonEncode(sections)),
        throwsFormatException,
      );
      final entries = sourcesFixture();
      (fixtureSection(entries)['entries']! as List<Object?>).add(
        fixtureEntry(entries),
      );
      expect(
        () => DataSources.fromJson(jsonEncode(entries)),
        throwsFormatException,
      );
    },
  );

  test('rejects malformed structures without accepting partial notices', () {
    for (final payload in [
      '[]',
      '{}',
      '{',
      jsonEncode(sourcesFixture()..['sections'] = 'invalid'),
      jsonEncode(sourcesFixture()..['introduction'] = null),
    ]) {
      expect(() => DataSources.fromJson(payload), throwsFormatException);
    }
  });
}
