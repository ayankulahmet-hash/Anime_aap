library;

/// Аниме атауларының 3 тілдегі (ағылшын/ромадзи, орысша, қазақша) жергілікті сөздігі.
/// Kitsu API ағылшын/ромадзи тілінде беретін атауларды қазақшаға аудару және
/// қазақша/орысша сұраныстарды Kitsu API-ге ағылшыншаға түрлендіріп іздеу үшін қолданылады.

class AnimeDictionaryEntry {
  /// Kitsu API-ге сұраныс ретінде жіберілетін түпнұсқа ағылшын/ромадзи атауы
  final String canonicalQuery;

  /// Kitsu API қайтаратын ағылшын немесе ромадзи кілттері мен үлгілері
  final List<String> matchPatterns;

  /// Қазақша ресми атауы (UI-ға шығарылатын)
  final String kazakhTitle;

  /// Орысша атауы (іздеу үшін)
  final String russianTitle;

  /// Қосымша іздеу кілт сөздері (синонимдер, танымал кейіпкерлер, т.б.)
  final List<String> keywords;

  const AnimeDictionaryEntry({
    required this.canonicalQuery,
    required this.matchPatterns,
    required this.kazakhTitle,
    required this.russianTitle,
    this.keywords = const [],
  });
}

/// Қолмен құрылған нақты AniList жазбасы (AniList ID -> {kk, ru, aliases})
class DictionaryEntry {
  final String aniListId;
  final String kk;
  final String ru;
  final List<String> aliases;

  const DictionaryEntry({
    required this.aniListId,
    required this.kk,
    required this.ru,
    this.aliases = const [],
  });
}

class AnimeDictionary {
  /// Қолмен енгізілген сөздік құрылымы (AniList ID -> {kk, ru, aliases})
  static const Map<String, DictionaryEntry> manualEntries = {
    '16498': DictionaryEntry(
      aniListId: '16498',
      kk: 'Титандар шабуылы',
      ru: 'Атака титанов',
      aliases: [
        'титандар шабуылы',
        'титандар шабуылы 1',
        'титандар шабуылы 1 маусым',
        'атака титанов',
        'атака титанов 1',
        'атака титанов 1 сезон',
        'shingeki no kyojin',
        'attack on titan',
      ],
    ),
    '20958': DictionaryEntry(
      aniListId: '20958',
      kk: 'Титандар шабуылы: 2-маусым',
      ru: 'Атака титанов 2',
      aliases: [
        'титандар шабуылы 2',
        'титандар шабуылы 2 маусым',
        'атака титанов 2',
        'атака титанов 2 сезон',
        'shingeki no kyojin 2',
        'attack on titan 2',
        'attack on titan season 2',
      ],
    ),
    '99147': DictionaryEntry(
      aniListId: '99147',
      kk: 'Титандар шабуылы: 3-маусым',
      ru: 'Атака титанов 3',
      aliases: [
        'титандар шабуылы 3',
        'титандар шабуылы 3 маусым',
        'атака титанов 3',
        'атака титанов 3 сезон',
        'shingeki no kyojin season 3',
        'attack on titan season 3',
      ],
    ),
    '104578': DictionaryEntry(
      aniListId: '104578',
      kk: 'Титандар шабуылы: 3-маусым, 2-бөлім',
      ru: 'Атака титанов 3 (Часть 2)',
      aliases: [
        'титандар шабуылы 3 маусым 2 болим',
        'титандар шабуылы 3 маусым 2 бөлім',
        'атака титанов 3 часть 2',
        'атака титанов 3 сезон 2 часть',
        'shingeki no kyojin season 3 part 2',
        'attack on titan season 3 part 2',
      ],
    ),
    '110277': DictionaryEntry(
      aniListId: '110277',
      kk: 'Титандар шабуылы: Финалдық маусым',
      ru: 'Атака титанов: Финал',
      aliases: [
        'титандар шабуылы финал',
        'титандар шабуылы финалдык маусым',
        'титандар шабуылы финалдық маусым',
        'атака титанов финал',
        'атака титанов финальный сезон',
        'shingeki no kyojin the final season',
        'attack on titan final season',
      ],
    ),
    '20': DictionaryEntry(
      aniListId: '20',
      kk: 'Наруто',
      ru: 'Наруто',
      aliases: [
        'наруто',
        'наруто 1',
        'naruto',
      ],
    ),
    '1735': DictionaryEntry(
      aniListId: '1735',
      kk: 'Наруто: Дауылды хроникалар',
      ru: 'Наруто: Ураганные хроники',
      aliases: [
        'наруто ураганные хроники',
        'наруто дауылды хроникалар',
        'naruto shippuuden',
        'naruto shippuden',
      ],
    ),
    '113415': DictionaryEntry(
      aniListId: '113415',
      kk: 'Сиқырлы шайқас',
      ru: 'Магическая битва',
      aliases: [
        'сиқырлы шайқас',
        'сикырлы шайкас',
        'сиқырлы шайқас 1',
        'магическая битва',
        'магическая битва 1',
        'магическая битва 1 сезон',
        'jujutsu kaisen',
      ],
    ),
    '145064': DictionaryEntry(
      aniListId: '145064',
      kk: 'Сиқырлы шайқас: 2-маусым',
      ru: 'Магическая битва 2',
      aliases: [
        'сиқырлы шайқас 2',
        'сикырлы шайкас 2',
        'магическая битва 2',
        'магическая битва 2 сезон',
        'jujutsu kaisen season 2',
        'jujutsu kaisen 2',
      ],
    ),
    '131573': DictionaryEntry(
      aniListId: '131573',
      kk: 'Сиқырлы шайқас 0',
      ru: 'Магическая битва 0',
      aliases: [
        'сиқырлы шайқас 0',
        'сикырлы шайкас 0',
        'магическая битва 0',
        'jujutsu kaisen 0',
      ],
    ),
    '21519': DictionaryEntry(
      aniListId: '21519',
      kk: 'Сенің есімің',
      ru: 'Твоё имя',
      aliases: [
        'сенің есімің',
        'сенин есимин',
        'твое имя',
        'твоё имя',
        'kimi no na wa',
        'your name',
      ],
    ),
  };

  /// Сұранысты қалыпқа келтіру (нормализация):
  /// trim, кіші әріпке келтіру, 'ё' -> 'е', тыныс белгілерін өшіру, бос орындарды біріктіру.
  static String normalize(String input) {
    return input
        .trim()
        .toLowerCase()
        .replaceAll('ё', 'е')
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static final Map<String, DictionaryEntry> _exactAliasMap = () {
    final map = <String, DictionaryEntry>{};
    for (final entry in manualEntries.values) {
      final normKk = normalize(entry.kk);
      final normRu = normalize(entry.ru);
      if (normKk.isNotEmpty) map[normKk] = entry;
      if (normRu.isNotEmpty) map[normRu] = entry;
      for (final a in entry.aliases) {
        final normA = normalize(a);
        if (normA.isNotEmpty) map[normA] = entry;
      }
    }
    return map;
  }();

  /// Сөздіктен дәл нормализацияланған кілт бойынша іздеу.
  /// Substring немесе `contains` ЕШҚАШАН қолданылмайды.
  static DictionaryEntry? lookupExact(String rawQuery) {
    final norm = normalize(rawQuery);
    if (norm.isEmpty) return null;
    return _exactAliasMap[norm];
  }

  static final RegExp _kazakhSpecificRegex =
      RegExp(r'[әіңғүұқөһӘІҢҒҮҰҚӨҺ]');
  static final RegExp _cyrillicRegex =
      RegExp(r'[\u0400-\u04FF\u0500-\u052F\u2DE0-\u2DFF\uA640-\uA69F]');

  /// Сұраныста қазақ тіліне ғана тән әріптердің (ә, і, ң, ғ, ү, ұ, қ, ө, һ) болуы
  static bool hasKazakhSpecificLetters(String text) =>
      _kazakhSpecificRegex.hasMatch(text);

  /// Сұраныста кириллица әріптерінің болуы
  static bool hasCyrillic(String text) =>
      _cyrillicRegex.hasMatch(text);
  /// AniList ID бойынша нақты қолмен енгізілген атаулар сөздігі (display-only).
  /// `titleKk` және `titleRu` ТЕК осы кестеден дәл AniList `id` бойынша алынады.
  static const Map<String, ({String kk, String ru})> byAniListId = {
    '16498': (kk: 'Титандар шабуылы', ru: 'Атака титанов'),
    '20958': (kk: 'Титандар шабуылы: 2-маусым', ru: 'Атака титанов 2'),
    '99147': (kk: 'Титандар шабуылы: 3-маусым', ru: 'Атака титанов 3'),
    '104578': (
      kk: 'Титандар шабуылы: 3-маусым, 2-бөлім',
      ru: 'Атака титанов 3 (Часть 2)',
    ),
    '110277': (
      kk: 'Титандар шабуылы: Финалдық маусым',
      ru: 'Атака титанов: Финал',
    ),
    '131681': (
      kk: 'Титандар шабуылы: Финалдық маусым, 2-бөлім',
      ru: 'Атака титанов: Финал (Часть 2)',
    ),
    '146984': (
      kk: 'Титандар шабуылы: Финалдық тараулар',
      ru: 'Атака титанов: Финальные главы',
    ),
    '101922': (kk: 'Жын қағушы', ru: 'Клинок, рассекающий демонов'),
    '112151': (
      kk: 'Жын қағушы: Шексіздік пойызы',
      ru: 'Клинок, рассекающий демонов: Бесконечный поезд',
    ),
    '142329': (
      kk: 'Жын қағушы: Қызыл шамдар орамы',
      ru: 'Клинок, рассекающий демонов: Квартал красных фонарей',
    ),
    '145139': (
      kk: 'Жын қағушы: Ұсталар ауылы',
      ru: 'Клинок, рассекающий демонов: Деревня кузнецов',
    ),
    '166240': (
      kk: 'Жын қағушы: Бағандар жаттығуы',
      ru: 'Клинок, рассекающий демонов: Тренировка столпов',
    ),
    '113415': (kk: 'Сиқырлы шайқас', ru: 'Магическая битва'),
    '131573': (kk: 'Сиқырлы шайқас 0', ru: 'Магическая битва 0'),
    '145064': (kk: 'Сиқырлы шайқас: 2-маусым', ru: 'Магическая битва 2'),
    '151807': (
      kk: 'Жалғыз деңгей көтеру',
      ru: 'Поднятие уровня в одиночку',
    ),
    '176496': (
      kk: 'Жалғыз деңгей көтеру: 2-маусым',
      ru: 'Поднятие уровня в одиночку 2',
    ),
    '127230': (kk: 'Шынжырлы ара адамы', ru: 'Человек-бензопила'),
    '154587': (
      kk: 'Соңғы сапарға шығарып салушы Фрирен',
      ru: 'Провожающая в последний путь Фрирен',
    ),
    '140960': (kk: 'Тыңшы отбасы', ru: 'Семья шпиона'),
    '1535': (kk: 'Өлім дәптері', ru: 'Тетрадь смерти'),
    '20': (kk: 'Наруто', ru: 'Наруто'),
    '1735': (
      kk: 'Наруто: Дауылды хроникалар',
      ru: 'Наруто: Ураганные хроники',
    ),
    '21': (kk: 'Бір бөлшек', ru: 'Ван Пис'),
    '269': (kk: 'Блич', ru: 'Блич'),
    '116674': (
      kk: 'Блич: Мыңжылдық қанды соғыс',
      ru: 'Блич: Тысячелетняя кровавая война',
    ),
    '5114': (
      kk: 'Құрыш алхимик: Бауырластық',
      ru: 'Стальной алхимик: Братство',
    ),
    '21459': (
      kk: 'Менің қаһармандық академиям',
      ru: 'Моя геройская академия',
    ),
    '20605': (kk: 'Токио гулі', ru: 'Токийский гуль'),
    '11061': (kk: 'Аңшы мен аңшы', ru: 'Охотник х Охотник'),
    '137822': (kk: 'Көк қапас', ru: 'Синяя тюрьма: Блю Лок'),
    '20464': (kk: 'Волейбол!!', ru: 'Волейбол!!'),
    '161645': (
      kk: 'Дәріханашының естеліктері',
      ru: 'Монолог фармацевта',
    ),
    '101348': (kk: 'Винланд туралы дастан', ru: 'Сага о Винланде'),
    '9253': (kk: 'Штейн қақпасы', ru: 'Врата Штейна'),
    '21087': (kk: 'Бір соққы адамы', ru: 'Ванпанчмен'),
    '21355': (
      kk: 'Басқа әлемде нөлден басталған өмір',
      ru: 'Жизнь с нуля в другом мире',
    ),
    '171018': (kk: 'Дандадан', ru: 'Дандадан'),
    '97940': (kk: 'Қара жоңышқа', ru: 'Чёрный клевер'),
    '21519': (kk: 'Сенің есімің', ru: 'Твоё имя'),
    '199': (kk: 'Елестер алып кеткендер', ru: 'Унесённые призраками'),
    '106286': (kk: 'Ауа райы перзенті', ru: 'Дитя погоды'),
    '142770': (kk: 'Судзумэ', ru: 'Судзумэ, закрывающая двери'),
    '19': (kk: 'Құбыжық', ru: 'Монстр'),
    '1575': (kk: 'Код Гиас', ru: 'Код Гиас'),
    '11757': (kk: 'Қылыш өнері онлайн', ru: 'Мастера Меча Онлайн'),
    '153288': (kk: '8-қайдзю', ru: 'Кайдзю №8'),
    '163270': (kk: 'Жел қайтарғыш', ru: 'Ветролом'),
    '151801': (kk: 'Сиқыр және бұлшықет', ru: 'Магия и мускулы'),
    '153518': (
      kk: 'Зындандағы дәмді тағамдар',
      ru: 'Подземелье вкусностей',
    ),
  };

  /// AniList ID бойынша қазақша атауды алу (тек дәл ID сәйкестігі, ойдан шығару жоқ).
  static String? getKazakhTitleById(String id) {
    return byAniListId[id.trim()]?.kk;
  }

  /// AniList ID бойынша орысша атауды алу (тек дәл ID сәйкестігі).
  static String? getRussianTitleById(String id) {
    return byAniListId[id.trim()]?.ru;
  }

  /// Нақты толық атауларға арналған жылдам іздеу кестесі (Direct Overrides)
  static const Map<String, String> _exactOverrides = {
    'kimetsu no yaiba: mugen ressha-hen': 'Жын қағушы: Шексіздік пойызы',
    'kimetsu no yaiba: yuukaku-hen': 'Жын қағушы: Қызыл шамдар орамы',
    'kimetsu no yaiba: katanakaji no sato-hen': 'Жын қағушы: Ұсталар ауылы',
    'chainsaw man: reze-hen': 'Шынжырлы ара адамы: Резе оқиғасы',
    'jujutsu kaisen 0': 'Сиқырлы шайқас 0',
    'fullmetal alchemist: brotherhood': 'Құрыш алхимик: Бауырластық',
    'naruto: shippuuden': 'Наруто: Дауылды хроникалар',
    'bleach: sennen kessen-hen': 'Блич: Мыңжылдық қанды соғыс',
    'haikyuu!!: gomi suteba no kessen':
        'Волейбол!!: Қоқыс алаңындағы шешуші шайқас',
    'tongari boushi no atelier': 'Үшкір қалпақ шеберханасы',
    'blue eye samurai': 'Көк көзді самурай',
  };

  /// 3 тілдегі танымал анимелердің негізгі сөздігі (30-дан астам туынды)
  static const List<AnimeDictionaryEntry> entries = [
    AnimeDictionaryEntry(
      canonicalQuery: 'Demon Slayer',
      matchPatterns: [
        'kimetsu no yaiba',
        'demon slayer',
        'blade of demon destruction',
      ],
      kazakhTitle: 'Жын қағушы',
      russianTitle: 'Клинок, рассекающий демонов',
      keywords: [
        'клинок',
        'рассекающий демонов',
        'истребитель демонов',
        'танжиро',
        'незуко',
        'демон слеер',
        'жын кагушы',
        'жын қағушы',
        'жын қағу',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Jujutsu Kaisen',
      matchPatterns: ['jujutsu kaisen', 'sorcery fight'],
      kazakhTitle: 'Сиқырлы шайқас',
      russianTitle: 'Магическая битва',
      keywords: [
        'магическая битва',
        'магичка',
        'годжо',
        'сукуна',
        'итадори',
        'мегуми',
        'джуджутсу',
        'сикырлы шайкас',
        'сиқырлы шайқас',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Attack on Titan',
      matchPatterns: ['attack on titan', 'shingeki no kyojin'],
      kazakhTitle: 'Титандар шабуылы',
      russianTitle: 'Атака титанов',
      keywords: [
        'атака титанов',
        'титаны',
        'эрен',
        'микаса',
        'леви',
        'шингеки',
        'титандар шабуылы',
        'титандар',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Solo Leveling',
      matchPatterns: ['solo leveling', 'ore dake level up na ken'],
      kazakhTitle: 'Жалғыз деңгей көтеру',
      russianTitle: 'Поднятие уровня в одиночку',
      keywords: [
        'поднятие уровня в одиночку',
        'поднятие уровня',
        'соло левелинг',
        'сон джин ву',
        'джинву',
        'жалғыз деңгей көтеру',
        'денгей котеру',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Chainsaw Man',
      matchPatterns: ['chainsaw man'],
      kazakhTitle: 'Шынжырлы ара адамы',
      russianTitle: 'Человек-бензопила',
      keywords: [
        'человек бензопила',
        'человек-бензопила',
        'бензопила',
        'пила',
        'денджи',
        'макима',
        'пауэр',
        'шынжырлы ара адамы',
        'ара адам',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Frieren',
      matchPatterns: ['frieren', 'sousou no frieren'],
      kazakhTitle: 'Соңғы сапарға шығарып салушы Фрирен',
      russianTitle: 'Провожающая в последний путь Фрирен',
      keywords: [
        'провожающая в последний путь фрирен',
        'фрирен',
        'ферн',
        'старк',
        'соңғы сапарға шығарып салушы фрирен',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'SPY x FAMILY',
      matchPatterns: ['spy x family', 'spy×family', 'spyfamily'],
      kazakhTitle: 'Тыңшы отбасы',
      russianTitle: 'Семья шпиона',
      keywords: [
        'семья шпиона',
        'шпионская семья',
        'шпион',
        'аня',
        'лойд',
        'йор',
        'спай фэмили',
        'тыңшы отбасы',
        'тыншы отбасы',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Death Note',
      matchPatterns: ['death note'],
      kazakhTitle: 'Өлім дәптері',
      russianTitle: 'Тетрадь смерти',
      keywords: [
        'тетрадь смерти',
        'лайт',
        'ягами',
        'рюк',
        'эль',
        'дес ноут',
        'өлім дәптері',
        'олим даптери',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Naruto',
      matchPatterns: ['naruto'],
      kazakhTitle: 'Наруто',
      russianTitle: 'Наруто',
      keywords: [
        'наруто',
        'шиппуден',
        'ураганные хроники',
        'саске',
        'сакура',
        'итачи',
        'какаши',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'One Piece',
      matchPatterns: ['one piece'],
      kazakhTitle: 'Бір бөлшек',
      russianTitle: 'Ван Пис',
      keywords: [
        'ван пис',
        'ванпис',
        'большой куш',
        'луффи',
        'зоро',
        'санджи',
        'уан пис',
        'бір бөлшек',
        'бир болшек',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Bleach',
      matchPatterns: ['bleach'],
      kazakhTitle: 'Блич',
      russianTitle: 'Блич',
      keywords: [
        'блич',
        'ичиго',
        'рукия',
        'айзен',
        'синигами',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Fullmetal Alchemist',
      matchPatterns: ['fullmetal alchemist', 'hagane no renkinjutsushi'],
      kazakhTitle: 'Құрыш алхимик',
      russianTitle: 'Стальной алхимик',
      keywords: [
        'стальной алхимик',
        'алхимик',
        'братство',
        'эдвард',
        'элрик',
        'құрыш алхимик',
        'курыш алхимик',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'My Hero Academia',
      matchPatterns: ['my hero academia', 'boku no hero academia'],
      kazakhTitle: 'Менің қаһармандық академиям',
      russianTitle: 'Моя геройская академия',
      keywords: [
        'моя геройская академия',
        'мга',
        'мидория',
        'деку',
        'бакуго',
        'всемогущий',
        'менің қаһармандық академиям',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Tokyo Ghoul',
      matchPatterns: ['tokyo ghoul'],
      kazakhTitle: 'Токио гулі',
      russianTitle: 'Токийский гуль',
      keywords: [
        'токийский гуль',
        'гуль',
        'канеки',
        'кен',
        'токио гулі',
        'токио гули',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Hunter x Hunter',
      matchPatterns: ['hunter x hunter'],
      kazakhTitle: 'Аңшы мен аңшы',
      russianTitle: 'Охотник х Охотник',
      keywords: [
        'охотник х охотник',
        'хантер',
        'гон',
        'киллуа',
        'курапика',
        'аңшы мен аңшы',
        'аншы мен аншы',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Dragon Ball',
      matchPatterns: ['dragon ball'],
      kazakhTitle: 'Айдаһар маржаны',
      russianTitle: 'Драконий жемчуг',
      keywords: [
        'драконий жемчуг',
        'драгонболл',
        'гоку',
        'вегета',
        'айдаһар маржаны',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Sword Art Online',
      matchPatterns: ['sword art online'],
      kazakhTitle: 'Қылыш өнері онлайн',
      russianTitle: 'Мастера Меча Онлайн',
      keywords: [
        'мастера меча онлайн',
        'сао',
        'кирито',
        'асуна',
        'қылыш өнері онлайн',
        'кылыш онери онлайн',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Blue Lock',
      matchPatterns: ['blue lock'],
      kazakhTitle: 'Көк қапас',
      russianTitle: 'Синяя тюрьма: Блю Лок',
      keywords: [
        'синяя тюрьма',
        'блю лок',
        'исаги',
        'бачира',
        'көк қапас',
        'кок капас',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Haikyuu',
      matchPatterns: ['haikyuu', 'haikyu'],
      kazakhTitle: 'Волейбол!!',
      russianTitle: 'Волейбол!!',
      keywords: [
        'волейбол',
        'хайкью',
        'хината',
        'кагеяма',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'The Apothecary Diaries',
      matchPatterns: ['the apothecary diaries', 'kusuriya no hitorigoto'],
      kazakhTitle: 'Дәріханашының естеліктері',
      russianTitle: 'Монолог фармацевта',
      keywords: [
        'монолог фармацевта',
        'фармацевт',
        'маомао',
        'джинши',
        'дәріханашының естеліктері',
        'дариханашынын естеликтери',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Vinland Saga',
      matchPatterns: ['vinland saga'],
      kazakhTitle: 'Винланд туралы дастан',
      russianTitle: 'Сага о Винланде',
      keywords: [
        'сага о винланде',
        'торфинн',
        'аскеладд',
        'викинги',
        'винланд туралы дастан',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Tokyo Revengers',
      matchPatterns: ['tokyo revengers'],
      kazakhTitle: 'Токио кектенушілері',
      russianTitle: 'Токийские мстители',
      keywords: [
        'токийские мстители',
        'мстители',
        'такемичи',
        'майки',
        'дракен',
        'токио кектенушілері',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Steins;Gate',
      matchPatterns: ['steins;gate', 'steins gate'],
      kazakhTitle: 'Штейн қақпасы',
      russianTitle: 'Врата Штейна',
      keywords: [
        'врата штейна',
        'окабе',
        'курусу',
        'маюри',
        'штейн қақпасы',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'One Punch Man',
      matchPatterns: ['one punch man', 'one-punch man'],
      kazakhTitle: 'Бір соққы адамы',
      russianTitle: 'Ванпанчмен',
      keywords: [
        'ванпанчмен',
        'ван панч мен',
        'сайтама',
        'генос',
        'бір соққы адамы',
        'бир соккы адамы',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Re:Zero',
      matchPatterns: [
        're:zero',
        're: zero',
        'rezero',
        're:zero kara hajimeru isekai seikatsu',
      ],
      kazakhTitle: 'Басқа әлемде нөлден басталған өмір',
      russianTitle: 'Жизнь с нуля в другом мире',
      keywords: [
        'жизнь с нуля в другом мире',
        'резеро',
        'субару',
        'эмилия',
        'рем',
        'басқа әлемде нөлден басталған өмір',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Dandadan',
      matchPatterns: ['dandadan'],
      kazakhTitle: 'Дандадан',
      russianTitle: 'Дандадан',
      keywords: [
        'дандадан',
        'окарун',
        'момо',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Black Clover',
      matchPatterns: ['black clover'],
      kazakhTitle: 'Қара жоңышқа',
      russianTitle: 'Чёрный клевер',
      keywords: [
        'черный клевер',
        'чёрный клевер',
        'аста',
        'юно',
        'қара жоңышқа',
        'кара жонышка',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Blue Eye Samurai',
      matchPatterns: ['blue eye samurai'],
      kazakhTitle: 'Көк көзді самурай',
      russianTitle: 'Голубоглазый самурай',
      keywords: [
        'голубоглазый самурай',
        'мизу',
        'көк көзді самурай',
        'самурай',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Dungeon Meshi',
      matchPatterns: ['dungeon meshi', 'delicious in dungeon'],
      kazakhTitle: 'Зындандағы дәмді тағамдар',
      russianTitle: 'Подземелье вкусностей',
      keywords: [
        'подземелье вкусностей',
        'лайос',
        'марсиль',
        'зындандағы дәмді тағамдар',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Boku no Kokoro no Yabai Yatsu',
      matchPatterns: [
        'boku no kokoro no yabai yatsu',
        'the dangers in my heart',
      ],
      kazakhTitle: 'Жүрегімдегі қауіп',
      russianTitle: 'Опасность в моём сердце',
      keywords: [
        'опасность в моем сердце',
        'опасность в моём сердце',
        'жүрегімдегі қауіп',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Detective Conan',
      matchPatterns: ['detective conan', 'meitantei conan', 'case closed'],
      kazakhTitle: 'Ұлы детектив Конан',
      russianTitle: 'Детектив Конан',
      keywords: [
        'детектив конан',
        'конан',
        'ұлы детектив конан',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Wind Breaker',
      matchPatterns: ['wind breaker'],
      kazakhTitle: 'Жел қайтарғыш',
      russianTitle: 'Ветролом',
      keywords: [
        'ветролом',
        'сакура',
        'жел қайтарғыш',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Mashle',
      matchPatterns: ['mashle'],
      kazakhTitle: 'Сиқыр және бұлшықет',
      russianTitle: 'Магия и мускулы',
      keywords: [
        'магия и мускулы',
        'мэшл',
        'сиқыр және бұлшықет',
      ],
    ),
    AnimeDictionaryEntry(
      canonicalQuery: 'Code Geass',
      matchPatterns: ['code geass'],
      kazakhTitle: 'Код Гиас',
      russianTitle: 'Код Гиас',
      keywords: [
        'код гиас',
        'лелуш',
        'зеро',
      ],
    ),
  ];

  /// Маусымдарды қазақшаға түрлендіру
  static String? _resolveSeasonSuffix(String titleLower) {
    if (titleLower.contains('the final season') ||
        titleLower.contains('final season')) {
      return 'Финалдық маусым';
    }
    if (titleLower.contains('7th season') || titleLower.contains('season 7')) {
      return '7-маусым';
    }
    if (titleLower.contains('6th season') || titleLower.contains('season 6')) {
      return '6-маусым';
    }
    if (titleLower.contains('5th season') || titleLower.contains('season 5')) {
      return '5-маусым';
    }
    if (titleLower.contains('4th season') || titleLower.contains('season 4')) {
      return '4-маусым';
    }
    if (titleLower.contains('3rd season') || titleLower.contains('season 3')) {
      return '3-маусым';
    }
    if (titleLower.contains('2nd season') || titleLower.contains('season 2')) {
      return '2-маусым';
    }
    if (titleLower.contains('part 2')) {
      return '2-бөлім';
    }
    if (titleLower.contains('part 3')) {
      return '3-бөлім';
    }
    if (titleLower.contains('the movie') || titleLower.endsWith(' movie')) {
      return 'Фильм';
    }
    return null;
  }

  /// Ағылшын/ромадзи түпнұсқа атауын алып, қазақша баламасын қайтарады.
  /// Сөздікте табылмаса, бастапқы [rawTitle] қайтарылады (fallback).
  static String getKazakhTitle(String rawTitle) {
    final trimmed = rawTitle.trim();
    if (trimmed.isEmpty) return rawTitle;

    final lower = trimmed.toLowerCase();

    // 1. Нақты арнайы толық атаулар (Direct override)
    if (_exactOverrides.containsKey(lower)) {
      return _exactOverrides[lower]!;
    }
    for (final entry in _exactOverrides.entries) {
      if (lower == entry.key ||
          lower.startsWith('${entry.key}:') ||
          lower.startsWith('${entry.key} -')) {
        return entry.value;
      }
    }

    // 2. Сөздіктегі негізгі анимелермен сәйкестендіру
    for (final entry in entries) {
      for (final pattern in entry.matchPatterns) {
        if (lower == pattern || lower.contains(pattern)) {
          final season = _resolveSeasonSuffix(lower);
          if (season != null) {
            return '${entry.kazakhTitle}: $season';
          }
          return entry.kazakhTitle;
        }
      }
    }

    // 3. Сөздікте табылмаса — түпнұсқа атын қалдыру (fallback)
    return rawTitle;
  }

  /// Анименің қазақша, ағылшынша немесе ромадзи атауынан сөздіктегі ресми Орысша атауын табу.
  /// Substring/contains қолданылмайды, тек нақты сәйкестік. Егер маусым немесе бөлім нөмірі болса,
  /// оны жоғалтпай сақтайды.
  static String? getRussianTitle(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return null;

    final lower = trimmed.toLowerCase();

    // Егер direct override кестесінде бар болса
    if (_exactOverrides.containsKey(lower)) {
      return _exactOverrides[lower];
    }

    // Маусым/бөлім жұрнағы бар ма екенін анықтау (мысалы, "Season 2", "2nd Season", "Part 2", "ТВ-2")
    final seasonSuffixMatch = RegExp(
      r'(:?\s*(?:season|сезон|маусым|part|часть|бөлім)\s*\d+|\s+\d+(?:st|nd|rd|th)?\s+(?:season|сезон)|\s+2nd\s+attack|\s+final\s+season|\s+финал)',
      caseSensitive: false,
    ).firstMatch(trimmed);

    final String baseTitle = seasonSuffixMatch != null
        ? trimmed.substring(0, seasonSuffixMatch.start).trim()
        : trimmed;
    final String? seasonSuffix = seasonSuffixMatch?.group(0)?.trim();

    final lowerBase = baseTitle.toLowerCase();

    for (final entry in entries) {
      final kk = entry.kazakhTitle.toLowerCase();
      final ru = entry.russianTitle.toLowerCase();
      final en = entry.canonicalQuery.toLowerCase();

      bool isMatch = lowerBase == ru ||
          lowerBase == kk ||
          lowerBase == en;

      if (!isMatch) {
        for (final p in entry.matchPatterns) {
          if (lowerBase == p.toLowerCase()) {
            isMatch = true;
            break;
          }
        }
      }

      if (isMatch) {
        if (seasonSuffix != null && seasonSuffix.isNotEmpty) {
          // Маусым жұрнағын жоғалтпай, орысша атауға қосып қайтару
          return '${entry.russianTitle} $seasonSuffix';
        }
        return entry.russianTitle;
      }
    }

    return null;
  }

  /// Пайдаланушы іздеу жолағына сөз жазғанда (қазақша, орысша немесе ағылшынша),
  /// сөздіктен іздеп, Kitsu API-ге сәйкес келетін canonical ағылшын атауын қайтарады.
  /// Табылмаса, [query] бастапқы күйінде API-ге тікелей жіберіледі.
  static String resolveSearchQuery(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return query;

    final q = trimmed.toLowerCase();

    // 1. Толық дәл сәйкестік немесе кілт сөздер арқылы іздеу
    for (final entry in entries) {
      // Қазақша атауымен сәйкестік
      final kkLower = entry.kazakhTitle.toLowerCase();
      if (q == kkLower ||
          q.contains(kkLower) ||
          (q.length >= 3 && kkLower.contains(q))) {
        return entry.canonicalQuery;
      }

      // Орысша атауымен сәйкестік
      final ruLower = entry.russianTitle.toLowerCase();
      if (q == ruLower ||
          q.contains(ruLower) ||
          (q.length >= 3 && ruLower.contains(q))) {
        return entry.canonicalQuery;
      }

      // Қосымша кілт сөздермен сәйкестік
      for (final keyword in entry.keywords) {
        final kLower = keyword.toLowerCase();
        if (q == kLower ||
            q.contains(kLower) ||
            (q.length >= 3 && kLower.contains(q))) {
          return entry.canonicalQuery;
        }
      }

      // Ағылшын үлгілерімен сәйкестік
      for (final pattern in entry.matchPatterns) {
        if (q == pattern ||
            q.contains(pattern) ||
            (q.length >= 3 && pattern.contains(q))) {
          return entry.canonicalQuery;
        }
      }
    }

    // 2. Сөздіктен табылмаса — тікелей өзін жіберу
    return trimmed;
  }

  /// Пайдаланушы мәтін жаза бастағанда (Real-time Autocomplete / Suggestions)
  /// қазақша, орысша, ағылшынша кілттер мен синонимдер бойынша іздеп, ұсыныстар тізімін береді.
  static List<AnimeSuggestion> getSuggestions(String query, {int limit = 6}) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final q = trimmed.toLowerCase();
    final normQ = normalize(trimmed);
    final List<_ScoredSuggestion> scored = [];
    final Set<String> added = {};

    // 1. Қолмен енгізілген нақты manualEntries тексеру
    for (final entry in manualEntries.values) {
      if (added.contains(entry.aniListId)) continue;
      final normKk = normalize(entry.kk);
      final normRu = normalize(entry.ru);

      int score = 0;
      String? hint;

      if (normKk == normQ || normRu == normQ) {
        score = 200;
      } else if (normKk.startsWith(normQ)) {
        score = 150;
      } else if (normRu.startsWith(normQ)) {
        score = 140;
        hint = entry.ru;
      } else {
        for (final a in entry.aliases) {
          final normA = normalize(a);
          if (normA == normQ) {
            score = 180;
            hint = a;
            break;
          } else if (normA.startsWith(normQ)) {
            score = 130;
            hint = a;
            break;
          }
        }
      }

      if (score > 0) {
        scored.add(
          _ScoredSuggestion(
            score: score,
            suggestion: AnimeSuggestion(
              aniListId: entry.aniListId,
              kazakhTitle: entry.kk,
              canonicalTitle: entry.aliases.isNotEmpty ? entry.aliases.first : entry.ru,
              russianTitle: entry.ru,
              matchedHint: hint,
            ),
          ),
        );
        added.add(entry.aniListId);
      }
    }

    for (final entry in entries) {
      if (added.contains(entry.canonicalQuery)) continue;

      final kk = entry.kazakhTitle.toLowerCase();
      final ru = entry.russianTitle.toLowerCase();
      final en = entry.canonicalQuery.toLowerCase();

      int score = 0;
      String? hint;

      if (kk.startsWith(q)) {
        score = 100;
      } else if (en.startsWith(q)) {
        score = 90;
      } else if (ru.startsWith(q)) {
        score = 85;
        hint = entry.russianTitle;
      } else if (kk.contains(q)) {
        score = 70;
      } else if (en.contains(q)) {
        score = 65;
      } else if (ru.contains(q)) {
        score = 60;
        hint = entry.russianTitle;
      } else {
        for (final k in entry.keywords) {
          final kl = k.toLowerCase();
          if (kl.startsWith(q) || kl.contains(q)) {
            score = 45;
            hint = k;
            break;
          }
        }
        if (score == 0) {
          for (final p in entry.matchPatterns) {
            final pl = p.toLowerCase();
            if (pl.startsWith(q) || pl.contains(q)) {
              score = 40;
              hint = p;
              break;
            }
          }
        }
      }

      if (score > 0) {
        scored.add(
          _ScoredSuggestion(
            score: score,
            suggestion: AnimeSuggestion(
              kazakhTitle: entry.kazakhTitle,
              canonicalTitle: entry.canonicalQuery,
              russianTitle: entry.russianTitle,
              matchedHint: hint,
            ),
          ),
        );
        added.add(entry.canonicalQuery);
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.map((s) => s.suggestion).take(limit).toList();
  }
}

/// Іздеу кезінде шығатын дайын подсказка (Suggestion) моделі
class AnimeSuggestion {
  /// AniList нақты идентификаторы (қолмен сөздіктен табылса)
  final String? aniListId;

  /// Басты қазақша атауы (мысалы, "Жын қағушы")
  final String kazakhTitle;

  /// Ағылшынша түпнұсқа атауы (мысалы, "Demon Slayer")
  final String canonicalTitle;

  /// Орысша баламасы (мысалы, "Клинок, рассекающий демонов")
  final String russianTitle;

  /// Ұсынылатын мәтін: "Қазақша атауы (Ағылшынша түпнұсқасы)"
  String get displayTitle => '$kazakhTitle ($canonicalTitle)';

  /// Қай тілде/кілтпен табылғаны туралы түсіндірме
  final String? matchedHint;

  const AnimeSuggestion({
    this.aniListId,
    required this.kazakhTitle,
    required this.canonicalTitle,
    required this.russianTitle,
    this.matchedHint,
  });
}

class _ScoredSuggestion {
  final int score;
  final AnimeSuggestion suggestion;
  const _ScoredSuggestion({required this.score, required this.suggestion});
}
