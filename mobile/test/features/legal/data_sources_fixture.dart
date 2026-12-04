Map<String, Object?> translations(String text) => {
  for (final language in ['en', 'ru', 'uk', 'de']) language: '$text-$language',
};

Map<String, Object?> sourcesFixture() => {
  'updated_at': '2026-12-03',
  'introduction': translations('Introduction'),
  'sections': [
    {
      'id': 'weather',
      'title': translations('Weather'),
      'entries': [
        {
          'id': 'met',
          'name': 'MET Norway',
          'description': translations('Description'),
          'license': translations('License'),
          'status': translations('Status'),
          'links': [
            {'label': 'Licence', 'url': 'https://example.org/licence'},
          ],
        },
      ],
    },
  ],
};

Map<String, Object?> fixtureSection(Map<String, Object?> data) =>
    (data['sections']! as List<Object?>).single! as Map<String, Object?>;

Map<String, Object?> fixtureEntry(Map<String, Object?> data) =>
    (fixtureSection(data)['entries']! as List<Object?>).single!
        as Map<String, Object?>;
