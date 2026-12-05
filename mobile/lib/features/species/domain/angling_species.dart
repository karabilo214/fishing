enum AnglingWater { freshwater, sea }

enum FreshwaterFishGroup {
  predators,
  carp,
  coarse,
  river,
  salmonids,
  whitefish,
  other,
}

const freshwaterFishGroups = <FreshwaterFishGroup, Map<String, String>>{
  FreshwaterFishGroup.predators: {
    'Esox lucius': 'Щука',
    'Perca fluviatilis': 'Окунь',
    'Sander lucioperca': 'Судак',
    'Silurus glanis': 'Сом',
    'Leuciscus aspius': 'Жерех',
    'Sander volgensis': 'Берш',
    'Lota lota': 'Налим',
  },
  FreshwaterFishGroup.carp: {
    'Cyprinus carpio': 'Карп',
    'Carassius carassius': 'Карась золотой',
    'Carassius gibelio': 'Карась серебряный',
    'Tinca tinca': 'Линь',
    'Ctenopharyngodon idella': 'Белый амур',
    'Hypophthalmichthys molitrix': 'Белый толстолобик',
    'Hypophthalmichthys nobilis': 'Пёстрый толстолобик',
  },
  FreshwaterFishGroup.coarse: {
    'Abramis brama': 'Лещ',
    'Blicca bjoerkna': 'Густера',
    'Rutilus rutilus': 'Плотва',
    'Scardinius erythrophthalmus': 'Краснопёрка',
    'Ballerus ballerus': 'Синец',
    'Ballerus sapa': 'Белоглазка',
    'Alburnus alburnus': 'Уклейка',
    'Pelecus cultratus': 'Чехонь',
    'Vimba vimba': 'Рыбец',
    'Chondrostoma nasus': 'Подуст',
  },
  FreshwaterFishGroup.river: {
    'Squalius cephalus': 'Голавль',
    'Leuciscus idus': 'Язь',
    'Barbus barbus': 'Усач обыкновенный',
    'Leuciscus leuciscus': 'Елец',
    'Gobio gobio': 'Пескарь',
    'Phoxinus phoxinus': 'Гольян',
  },
  FreshwaterFishGroup.salmonids: {
    'Salmo salar': 'Атлантический лосось',
    'Salmo trutta': 'Кумжа',
    'Oncorhynchus mykiss': 'Радужная форель',
    'Salvelinus fontinalis': 'Ручьевая палия',
    'Salvelinus alpinus': 'Арктический голец',
    'Thymallus thymallus': 'Хариус',
    'Hucho hucho': 'Дунайский лосось',
  },
  FreshwaterFishGroup.whitefish: {
    'Coregonus lavaretus': 'Европейский сиг',
    'Coregonus albula': 'Ряпушка',
    'Coregonus peled': 'Пелядь',
  },
  FreshwaterFishGroup.other: {
    'Gymnocephalus cernua': 'Ёрш',
    'Perccottus glenii': 'Ротан',
    'Neogobius melanostomus': 'Бычок-кругляк',
    'Neogobius fluviatilis': 'Бычок-песочник',
    'Ponticola kessleri': 'Бычок-головач',
    'Lepomis gibbosus': 'Солнечный окунь',
    'Micropterus nigricans': 'Большеротый окунь',
    'Osmerus eperlanus': 'Европейская корюшка',
    'Ictalurus punctatus': 'Канальный сомик',
    'Ameiurus nebulosus': 'Бурый сомик',
  },
};

/// Species documented in European recreational sea catches.
/// See docs/SPECIES_CATALOG.md for sources and geographic coverage.
const marineAnglingSpecies = <String>{
  'Belone belone',
  'Clupea harengus',
  'Conger conger',
  'Coris julis',
  'Dicentrarchus labrax',
  'Diplodus annularis',
  'Diplodus sargus',
  'Diplodus vulgaris',
  'Gadus morhua',
  'Labrus bergylta',
  'Limanda limanda',
  'Lithognathus mormyrus',
  'Merlangius merlangus',
  'Mugil cephalus',
  'Platichthys flesus',
  'Pleuronectes platessa',
  'Pollachius pollachius',
  'Pollachius virens',
  'Pomatomus saltatrix',
  'Salmo salar',
  'Salmo trutta',
  'Sarda sarda',
  'Sarpa salpa',
  'Scomber scombrus',
  'Serranus cabrilla',
  'Serranus scriba',
  'Solea solea',
  'Sparus aurata',
  'Spondyliosoma cantharus',
  'Thunnus thynnus',
  'Trachurus mediterraneus',
  'Trachurus trachurus',
  'Trisopterus luscus',
};

final Map<String, FreshwaterFishGroup> _freshwaterGroupByName = {
  for (final group in freshwaterFishGroups.entries)
    for (final name in group.value.keys) name: group.key,
};

Iterable<String> anglingSpecies(AnglingWater water) => switch (water) {
  AnglingWater.freshwater => _freshwaterGroupByName.keys,
  AnglingWater.sea => marineAnglingSpecies,
};

FreshwaterFishGroup? freshwaterAnglingGroup(String scientificName) =>
    _freshwaterGroupByName[scientificName];

String? anglingDisplayName(String scientificName, String languageCode) =>
    switch (languageCode) {
      'ru' =>
        freshwaterFishGroups[freshwaterAnglingGroup(
          scientificName,
        )]?[scientificName],
      'de' when scientificName == 'Micropterus nigricans' => 'Forellenbarsch',
      'en' when scientificName == 'Micropterus nigricans' => 'Largemouth bass',
      'uk' when scientificName == 'Micropterus nigricans' =>
        'Великоротий окунь',
      _ => null,
    };

/// Older inland sources still use these unambiguous names.
String? freshwaterAnglingName(String scientificName) {
  final canonical = switch (scientificName) {
    'Aspius aspius' => 'Leuciscus aspius',
    'Abramis ballerus' => 'Ballerus ballerus',
    'Abramis sapa' => 'Ballerus sapa',
    'Neogobius kessleri' => 'Ponticola kessleri',
    _ => scientificName,
  };
  return freshwaterAnglingGroup(canonical) == null ? null : canonical;
}
