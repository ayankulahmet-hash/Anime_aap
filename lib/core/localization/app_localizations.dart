import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'locale_provider.dart';

/// 3 тілді (Қазақша - kk, Орысша - ru, Ағылшынша - en) локализация жүйесі.
/// Барлық аудармалар жадта сақталады: key -> {kk, ru, en}.
/// Жоқ кілттер үшін fallback тәртібі: currentLanguage -> en -> key.
class AppLocalizations {
  final Locale locale;

  const AppLocalizations(this.locale);

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        AppLocalizations(localeNotifier.locale);
  }

  /// Барлық интерфейс мәтіндерінің сөздігі: key -> {kk, ru, en}
  static const Map<String, Map<String, String>> translations = {
    // ── Navigation ──
    'nav_home': {
      'kk': 'Басты бет',
      'ru': 'Главная',
      'en': 'Home',
    },
    'nav_search': {
      'kk': 'Іздеу',
      'ru': 'Поиск',
      'en': 'Search',
    },
    'nav_saved': {
      'kk': 'Сақталғандар',
      'ru': 'Избранное',
      'en': 'Saved',
    },
    'nav_settings': {
      'kk': 'Баптаулар',
      'ru': 'Настройки',
      'en': 'Settings',
    },
    'nav_notifications': {
      'kk': 'Хабарламалар',
      'ru': 'Уведомления',
      'en': 'Notifications',
    },
    'nav_profile': {
      'kk': 'Профиль',
      'ru': 'Профиль',
      'en': 'Profile',
    },

    // ── Common Buttons & Actions ──
    'watch_now': {
      'kk': 'Көру',
      'ru': 'Смотреть',
      'en': 'Watch Now',
    },
    'btn_watch': {
      'kk': 'Көру',
      'ru': 'Смотреть',
      'en': 'Watch Now',
    },
    'btn_watch_ep_1': {
      'kk': '1-серияны көру',
      'ru': 'Смотреть 1-ю серию',
      'en': 'Watch Episode 1',
    },
    'btn_continue_watching_ep': {
      'kk': 'Жалғастыру: {num}-серия ({time})',
      'ru': 'Продолжить: {num} серия ({time})',
      'en': 'Continue: Ep {num} ({time})',
    },
    'back': {
      'kk': 'Артқа',
      'ru': 'Назад',
      'en': 'Back',
    },
    'see_all': {
      'kk': 'Толығырақ',
      'ru': 'Подробнее',
      'en': 'See All',
    },
    'btn_more': {
      'kk': 'Толығырақ',
      'ru': 'Подробнее',
      'en': 'See All',
    },
    'show_less': {
      'kk': 'Жасыру',
      'ru': 'Скрыть',
      'en': 'Show Less',
    },
    'reset': {
      'kk': 'Тазарту',
      'ru': 'Сбросить',
      'en': 'Reset',
    },
    'reset_tooltip': {
      'kk': 'Бастапқы күйге қайтару',
      'ru': 'Сбросить настройки',
      'en': 'Reset to default',
    },
    'retry': {
      'kk': 'Қайта көру',
      'ru': 'Повторить',
      'en': 'Retry',
    },
    'player_retry': {
      'kk': 'Қайталау',
      'ru': 'Повторить',
      'en': 'Retry',
    },
    'cancel': {
      'kk': 'Бас тарту',
      'ru': 'Отмена',
      'en': 'Cancel',
    },
    'delete': {
      'kk': 'Өшіру',
      'ru': 'Удалить',
      'en': 'Delete',
    },
    'all': {
      'kk': 'Барлығы',
      'ru': 'Все',
      'en': 'All',
    },
    'btn_save': {
      'kk': 'Сақтау',
      'ru': 'Сохранить',
      'en': 'Save',
    },
    'btn_saved': {
      'kk': 'Сақталған',
      'ru': 'Сохранено',
      'en': 'Saved',
    },
    'trailer': {
      'kk': 'Трейлер',
      'ru': 'Трейлер',
      'en': 'Trailer',
    },
    'play': {
      'kk': 'Ойнату',
      'ru': 'Воспроизвести',
      'en': 'Play',
    },

    // ── Home Screen & Promo Badges ──
    'promo_featured': {
      'kk': 'ҰСЫНЫС',
      'ru': 'РЕКОМЕНДАЦИЯ',
      'en': 'FEATURED',
    },
    'promo_new_season': {
      'kk': 'ЖАҢА МАУСЫМ',
      'ru': 'НОВЫЙ СЕЗОН',
      'en': 'NEW SEASON',
    },
    'promo_most_anticipated': {
      'kk': 'КӨП КҮТІЛГЕН',
      'ru': 'ОЖИДАЕМОЕ',
      'en': 'MOST ANTICIPATED',
    },
    'promo_top_rated': {
      'kk': 'ЖОҒАРЫ РЕЙТИНГ',
      'ru': 'ВЫСОКИЙ РЕЙТИНГ',
      'en': 'TOP RATED',
    },
    'promo_best_hit': {
      'kk': 'ҮЗДІК ХИТ',
      'ru': 'ЛУЧШИЙ ХИТ',
      'en': 'BEST HIT',
    },
    'promo_special_collection': {
      'kk': 'АРНАЙЫ ТОПТАМА',
      'ru': 'СПЕЦПОДБОРКА',
      'en': 'SPECIAL COLLECTION',
    },
    'title_popular_now': {
      'kk': 'Қазір танымал',
      'ru': 'Популярно сейчас',
      'en': 'Popular Now',
    },
    'title_top_rated': {
      'kk': 'Жоғары рейтингті туындылар',
      'ru': 'Топ рейтинга',
      'en': 'Top Rated',
    },
    'title_continue_watching': {
      'kk': 'Көруді жалғастыру',
      'ru': 'Продолжить просмотр',
      'en': 'Continue Watching',
    },
    'title_anime_movies': {
      'kk': 'Аниме фильмдер',
      'ru': 'Аниме-фильмы',
      'en': 'Anime Movies',
    },
    'hero_top_anime': {
      'kk': 'ТОП АНИМЕ',
      'ru': 'ТОП АНИМЕ',
      'en': 'TOP ANIME',
    },
    'badge_top': {
      'kk': 'ТОП',
      'ru': 'ТОП',
      'en': 'TOP',
    },
    'opening_section_toast': {
      'kk': '«{title}» бөлімі ашылуда…',
      'ru': 'Открывается раздел «{title}»…',
      'en': 'Opening "{title}"…',
    },
    'empty_data_title': {
      'kk': 'Деректер табылмады',
      'ru': 'Данные не найдены',
      'en': 'No data found',
    },
    'empty_section_subtitle': {
      'kk': 'Қазірше бұл бөлім бос',
      'ru': 'Этот раздел пока пуст',
      'en': 'This section is currently empty',
    },
    'empty_genre_title': {
      'kk': 'Бұл жанрда аниме табылмады',
      'ru': 'В этом жанре аниме не найдено',
      'en': 'No anime found in this genre',
    },

    // ── Errors (User-Friendly, No Raw Exceptions) ──
    'error_load_data': {
      'kk': 'Деректерді жүктеу мүмкін болмады. Интернет байланысын тексеріңіз.',
      'ru': 'Не удалось загрузить данные. Проверьте подключение к интернету.',
      'en': 'Failed to load data. Please check your internet connection.',
    },
    'error_network': {
      'kk': 'Желі қатесі. Интернет байланысын тексеріп, қайта көріңіз.',
      'ru': 'Ошибка сети. Проверьте интернет и попробуйте снова.',
      'en': 'Network error. Please check your connection and try again.',
    },
    'error_search': {
      'kk': 'Іздеу кезінде қате кетті. Қайта көріңіз.',
      'ru': 'Произошла ошибка при поиске. Попробуйте снова.',
      'en': 'An error occurred while searching. Please try again.',
    },

    // ── Six UI States (Unified Design System) ──
    'loading_please_wait': {
      'kk': 'Деректер жүктелуде... Күте тұрыңыз',
      'ru': 'Загружаем данные... Пожалуйста, подождите',
      'en': 'Loading... Please wait',
    },
    'error_state_network': {
      'kk': 'Интернет байланысын тексеріңіз',
      'ru': 'Проверьте подключение к сети',
      'en': 'Check your internet connection',
    },
    'error_state_not_found': {
      'kk': 'Бұл аниме әзірге қолжетімсіз',
      'ru': 'Это аниме пока недоступно',
      'en': 'This anime is not available yet',
    },
    'error_state_audio_unavailable': {
      'kk': 'Бұл дыбыстама қолжетімсіз. Басқасын таңдап көріңіз',
      'ru': 'Эта озвучка недоступна. Выберите другую',
      'en': 'This audio is unavailable. Try another one',
    },
    'error_state_server_unreachable': {
      'kk': 'Сервер қолжетімсіз. Кейінірек қайталаңыз',
      'ru': 'Сервер недоступен. Повторите позже',
      'en': 'Server unreachable. Try again later',
    },
    'error_state_generic': {
      'kk': 'Қате болды. Қайта көріңіз',
      'ru': 'Что-то пошло не так. Повторите',
      'en': 'Something went wrong. Try again',
    },
    'saved_added_snackbar': {
      'kk': 'Аниме сақталғандар тізіміне қосылды',
      'ru': 'Аниме добавлено в избранное',
      'en': 'Anime added to saved list',
    },
    'saved_view_list_action': {
      'kk': 'Тізімді ашу',
      'ru': 'Открыть список',
      'en': 'Open list',
    },
    'saved_removed_snackbar': {
      'kk': 'Аниме сақталғандардан өшірілді',
      'ru': 'Аниме удалено из избранного',
      'en': 'Anime removed from saved list',
    },
    'action_undo': {
      'kk': 'Қайтару',
      'ru': 'Отменить',
      'en': 'Undo',
    },
    'history_cleared_snackbar': {
      'kk': 'Көру тарихы тазартылды',
      'ru': 'История просмотров очищена',
      'en': 'History cleared',
    },
    'saved_empty_desc_unified': {
      'kk': 'Бұл жер әзірге бос. Ұнаған анимені сақтап қойыңыз.',
      'ru': 'Здесь пока пусто. Сохраните понравившееся аниме.',
      'en': 'Nothing here yet. Save an anime you like.',
    },
    'saved_empty_cta_home': {
      'kk': 'Басты бетке өту',
      'ru': 'Перейти на главную',
      'en': 'Go to Home',
    },
    'search_empty_filters': {
      'kk': 'Сүзгі бойынша ештеңе табылмады',
      'ru': 'По фильтрам ничего не найдено',
      'en': 'Nothing found with these filters',
    },
    'search_clear_filters_cta': {
      'kk': 'Сүзгілерді тазарту',
      'ru': 'Сбросить фильтры',
      'en': 'Clear filters',
    },
    'search_empty_query': {
      'kk': '«{query}» бойынша ештеңе табылмады',
      'ru': 'По запросу «{query}» ничего не найдено',
      'en': 'Nothing found for «{query}»',
    },
    'search_empty_query_hint': {
      'kk': 'Атауды ағылшын, орыс немесе ромадзи тілінде енгізіп көріңіз',
      'ru': 'Попробуйте ввести название на английском, русском или ромадзи',
      'en': 'Try searching in English, Russian, or romaji',
    },
    'confirm_clear_title': {
      'kk': 'Тізімді тазарту',
      'ru': 'Очистить список',
      'en': 'Clear all',
    },
    'confirm_clear_message': {
      'kk': 'Сақталғандар мен көру тарихын тазартуды растайсыз ба? Бұл әрекетті қайтару мүмкін емес.',
      'ru': 'Вы уверены, что хотите очистить сохранённое и историю просмотров? Это действие нельзя отменить.',
      'en': 'Are you sure you want to clear your saved list and history? This action cannot be undone.',
    },
    'confirm_clear_btn': {
      'kk': 'Иә, тазарту',
      'ru': 'Да, очистить',
      'en': 'Yes, clear',
    },
    'warning_releasing_episodes': {
      'kk': 'Бұл аниме әлі шығып жатыр. Тек шыққан бөлімдер көрсетілген.',
      'ru': 'Это аниме ещё выходит. Показаны только вышедшие серии.',
      'en': 'This anime is still airing. Only released episodes are shown.',
    },
    'warning_fallback_audio': {
      'kk': 'Таңдалған дыбыстамада бұл бөлім жоқ. Қосылды: {audio}',
      'ru': 'В выбранной озвучке нет этой серии. Включено: {audio}',
      'en': 'This episode is not available in the selected audio. Playing: {audio}',
    },

    // ── Local Demo Profile & Auth (Strict Validation) ──
    'auth_title_sign_in': {
      'kk': 'Кіру',
      'ru': 'Вход',
      'en': 'Sign In',
    },
    'auth_title_sign_up': {
      'kk': 'Тіркелу',
      'ru': 'Регистрация',
      'en': 'Sign Up',
    },
    'auth_subtitle_sign_in': {
      'kk': 'Жүйеге кіру үшін деректеріңізді енгізіңіз',
      'ru': 'Введите данные для входа в систему',
      'en': 'Enter your credentials to sign in',
    },
    'auth_subtitle_sign_up': {
      'kk': 'Жаңа демо-аккаунт ашу',
      'ru': 'Создайте новый демо-аккаунт',
      'en': 'Create a new demo account',
    },
    'auth_label_email': {
      'kk': 'Электрондық пошта',
      'ru': 'Электронная почта',
      'en': 'Email',
    },
    'auth_hint_email': {
      'kk': 'name@gmail.com',
      'ru': 'name@gmail.com',
      'en': 'name@gmail.com',
    },
    'auth_label_password': {
      'kk': 'Құпиясөз',
      'ru': 'Пароль',
      'en': 'Password',
    },
    'auth_hint_password': {
      'kk': 'Кемінде 6 таңба',
      'ru': 'Минимум 6 символов',
      'en': 'At least 6 characters',
    },
    'auth_label_username': {
      'kk': 'Пайдаланушы аты',
      'ru': 'Имя пользователя',
      'en': 'Username',
    },
    'auth_hint_username': {
      'kk': 'Атыңызды жазыңыз',
      'ru': 'Введите ваше имя',
      'en': 'Enter your name',
    },
    'auth_btn_sign_in': {
      'kk': 'Кіру',
      'ru': 'Войти',
      'en': 'Sign In',
    },
    'auth_btn_sign_up': {
      'kk': 'Тіркелу',
      'ru': 'Зарегистрироваться',
      'en': 'Sign Up',
    },
    'auth_switch_to_sign_up': {
      'kk': 'Аккаунтыңыз жоқ па? Тіркелу',
      'ru': 'Нет аккаунта? Зарегистрироваться',
      'en': 'Don\'t have an account? Sign Up',
    },
    'auth_switch_to_sign_in': {
      'kk': 'Аккаунтыңыз бар ма? Кіру',
      'ru': 'Уже есть аккаунт? Войти',
      'en': 'Already have an account? Sign In',
    },
    'auth_demo_note': {
      'kk': 'Бұл demo-профиль: деректер тек осы құрылғыда сақталады',
      'ru': 'Это демо-профиль: данные хранятся только на этом устройстве',
      'en': 'This is a demo profile: data is stored on this device only',
    },
    'auth_tooltip_toggle_password': {
      'kk': 'Құпиясөзді көрсету немесе жасыру',
      'ru': 'Показать или скрыть пароль',
      'en': 'Show or hide password',
    },
    'auth_form_error_snackbar': {
      'kk': 'Формадағы қателерді түзетіңіз',
      'ru': 'Исправьте ошибки в форме',
      'en': 'Please fix the errors in the form',
    },
    'auth_error_email_empty': {
      'kk': 'Электрондық поштаңызды енгізіңіз (мысалы: name@gmail.com)',
      'ru': 'Введите электронную почту (например: name@gmail.com)',
      'en': 'Please enter your email address (e.g., name@gmail.com)',
    },
    'auth_error_email_invalid': {
      'kk': 'Gmail адресі қате жазылды! Дұрыс форматы: example@gmail.com',
      'ru': 'Неверный формат Gmail! Правильный формат: example@gmail.com',
      'en': 'Invalid Gmail format! Correct format: example@gmail.com',
    },
    'auth_error_email_typo': {
      'kk': 'Мүмкін, @gmail.com деп жазғыңыз келген шығар?',
      'ru': 'Возможно, вы имели в виду @gmail.com?',
      'en': 'Did you mean @gmail.com?',
    },
    'auth_error_password_length': {
      'kk': 'Құпиясөз кемінде {min} таңбадан тұруы керек',
      'ru': 'Пароль должен содержать минимум {min} символов',
      'en': 'Password must be at least {min} characters long',
    },
    'auth_error_username_length': {
      'kk': 'Атыңызды енгізіңіз (кемінде {min} таңба)',
      'ru': 'Введите имя (минимум {min} символа)',
      'en': 'Enter your name (at least {min} characters)',
    },
    'auth_error_username_invalid': {
      'kk': 'Атыңызда тек әріптер, сандар мен бос орындар болуы керек',
      'ru': 'Имя может содержать только буквы, цифры и пробелы',
      'en': 'Name can only contain letters, numbers, and spaces',
    },
    'auth_error_already_registered': {
      'kk': 'Бұл пошта бойынша аккаунт тіркелген, жүйеге кіріңіз',
      'ru': 'Этот адрес уже зарегистрирован, пожалуйста, войдите',
      'en': 'This email is already registered, please sign in',
    },
    'auth_error_no_account': {
      'kk': 'Аккаунт табылмады. Алдымен тіркеліңіз',
      'ru': 'Аккаунт не найден, сначала зарегистрируйтесь',
      'en': 'No account found, please sign up first',
    },
    'auth_error_wrong_credentials': {
      'kk': 'Электрондық пошта немесе құпиясөз қате',
      'ru': 'Неверный email или пароль',
      'en': 'Wrong email or password',
    },
    'auth_success_registered': {
      'kk': 'Тіркелу сәтті аяқталды! Қош келдіңіз!',
      'ru': 'Регистрация прошла успешно! Добро пожаловать!',
      'en': 'Registration successful! Welcome!',
    },
    'auth_success_logged_in': {
      'kk': 'Кіру сәтті аяқталды!',
      'ru': 'Вход выполнен успешно!',
      'en': 'Signed in successfully!',
    },
    'auth_confirm_replace_title': {
      'kk': 'Жаңа аккаунт тіркеу',
      'ru': 'Регистрация нового аккаунта',
      'en': 'Register new account',
    },
    'auth_confirm_replace_message': {
      'kk': 'Құрылғыда басқа жергілікті профиль бар. Оны ауыстырғыңыз келе ме?',
      'ru': 'На устройстве уже есть другой локальный профиль. Заменить его?',
      'en': 'A different local profile exists on this device. Replace it?',
    },
    'auth_confirm_replace_btn': {
      'kk': 'Ауыстыру',
      'ru': 'Заменить',
      'en': 'Replace',
    },
    'profile_sign_in_or_up': {
      'kk': 'Кіру немесе Тіркелу',
      'ru': 'Войти или Регистрация',
      'en': 'Sign in or Sign up',
    },
    'profile_not_logged_in_title': {
      'kk': 'Қош келдіңіз!',
      'ru': 'Добро пожаловать!',
      'en': 'Welcome!',
    },
    'profile_not_logged_in_subtitle': {
      'kk': 'Жеке профильге кіріңіз немесе жаңасын ашыңыз',
      'ru': 'Войдите в профиль или создайте новый',
      'en': 'Sign in to your profile or create a new one',
    },
    'profile_btn_sign_out': {
      'kk': 'Шығу',
      'ru': 'Выйти',
      'en': 'Sign out',
    },
    'profile_confirm_sign_out_title': {
      'kk': 'Аккаунттан шығу',
      'ru': 'Выход из аккаунта',
      'en': 'Sign out',
    },
    'profile_confirm_sign_out_message': {
      'kk': 'Жүйеден шығуды растайсыз ба? Жергілікті деректеріңіз сақталады.',
      'ru': 'Вы уверены, что хотите выйти? Ваши локальные данные сохранятся.',
      'en': 'Are you sure you want to sign out? Your local data will be saved.',
    },
    'profile_btn_delete_profile': {
      'kk': 'Профильді өшіру',
      'ru': 'Удалить профиль',
      'en': 'Delete profile',
    },
    'profile_confirm_delete_title': {
      'kk': 'Профильді өшіру',
      'ru': 'Удаление профиля',
      'en': 'Delete profile',
    },
    'profile_confirm_delete_message': {
      'kk': 'Профиль мен оған байланған барлық құпия деректер құрылғыдан толық жойылады. Растайсыз ба?',
      'ru': 'Профиль и все связанные данные будут полностью удалены с устройства. Подтверждаете?',
      'en': 'The profile and all associated data will be completely deleted from this device. Are you sure?',
    },
    'profile_signed_out_snackbar': {
      'kk': 'Жүйеден шықтыңыз',
      'ru': 'Вы вышли из системы',
      'en': 'Signed out',
    },
    'profile_deleted_snackbar': {
      'kk': 'Профиль толық өшірілді',
      'ru': 'Профиль удалён',
      'en': 'Profile deleted',
    },

    // ── Search & Filters ──
    'search_hint': {
      'kk': 'Аниме атауын жазыңыз...',
      'ru': 'Введите название аниме...',
      'en': 'Enter anime title...',
    },
    'search_placeholder': {
      'kk': 'Аниме, кейіпкер немесе жанр іздеу…',
      'ru': 'Поиск аниме, персонажа или жанра…',
      'en': 'Search anime, character, or genre…',
    },
    'search_suggestions': {
      'kk': 'Ұсыныстар',
      'ru': 'Подсказки',
      'en': 'Suggestions',
    },
    'filters': {
      'kk': 'Сүзгілер',
      'ru': 'Фильтры',
      'en': 'Filters',
    },
    'filter_format': {
      'kk': 'Формат',
      'ru': 'Формат',
      'en': 'Format',
    },
    'filter_status': {
      'kk': 'Күйі',
      'ru': 'Статус',
      'en': 'Status',
    },
    'filter_year': {
      'kk': 'Жыл',
      'ru': 'Год',
      'en': 'Year',
    },
    'filter_sort': {
      'kk': 'Сұрыптау',
      'ru': 'Сортировка',
      'en': 'Sort By',
    },
    'filter_genres': {
      'kk': 'Жанрлар',
      'ru': 'Жанры',
      'en': 'Genres',
    },
    'sort_popularity': {
      'kk': 'Танымалдылық',
      'ru': 'Популярность',
      'en': 'Popularity',
    },
    'sort_score': {
      'kk': 'Рейтинг',
      'ru': 'Рейтинг',
      'en': 'Score',
    },
    'sort_trending': {
      'kk': 'Трендте',
      'ru': 'В тренде',
      'en': 'Trending',
    },
    'sort_newest': {
      'kk': 'Жаңасы',
      'ru': 'Новинки',
      'en': 'Newest',
    },
    'show_results': {
      'kk': 'Нәтижелерді көрсету',
      'ru': 'Показать результаты',
      'en': 'Show Results',
    },
    'search_empty_title': {
      'kk': 'Ештеңе табылмады',
      'ru': 'Ничего не найдено',
      'en': 'Nothing found',
    },
    'search_empty_subtitle': {
      'kk': 'Басқа сөзбен іздеп көріңіз немесе сүзгілерді өзгертіңіз',
      'ru': 'Попробуйте другой запрос или измените фильтры',
      'en': 'Try a different keyword or adjust your filters',
    },
    'search_try_en_ru_romaji': {
      'kk': 'Ағылшын, орыс немесе ромадзи атауын байқап көріңіз',
      'ru': 'Попробуйте название на английском, русском или ромадзи',
      'en': 'Try the English, Russian or romaji title',
    },
    'clear_filters': {
      'kk': 'Сүзгіні тазарту',
      'ru': 'Сбросить фильтры',
      'en': 'Clear Filters',
    },
    'filter_older_years': {
      'kk': 'Ескірек',
      'ru': 'Старше',
      'en': 'Older',
    },
    'suggestions_count_anime': {
      'kk': '{count} аниме',
      'ru': '{count} аниме',
      'en': '{count} anime',
    },
    'suggestions_match_hint': {
      'kk': 'Сәйкестік: {hint}',
      'ru': 'Совпадение: {hint}',
      'en': 'Match: {hint}',
    },

    // ── Anime Formats & Statuses & Units ──
    'format_tv': {
      'kk': 'Сериал',
      'ru': 'Сериал',
      'en': 'TV Series',
    },
    'format_tv_short': {
      'kk': 'Қысқа сериал',
      'ru': 'Короткий сериал',
      'en': 'TV Short',
    },
    'format_movie': {
      'kk': 'Фильм',
      'ru': 'Фильм',
      'en': 'Movie',
    },
    'format_movie_full': {
      'kk': 'Толықметражды фильм',
      'ru': 'Полнометражный фильм',
      'en': 'Feature Film',
    },
    'format_ova': {
      'kk': 'OVA',
      'ru': 'OVA',
      'en': 'OVA',
    },
    'format_ona': {
      'kk': 'ONA',
      'ru': 'ONA',
      'en': 'ONA',
    },
    'format_special': {
      'kk': 'Арнайы',
      'ru': 'Спешл',
      'en': 'Special',
    },
    'format_music': {
      'kk': 'Музыка',
      'ru': 'Музыка',
      'en': 'Music',
    },
    'status_releasing': {
      'kk': 'Шығып жатыр',
      'ru': 'Онгоинг',
      'en': 'Releasing',
    },
    'status_ongoing_chip': {
      'kk': 'Онгоинг',
      'ru': 'Онгоинг',
      'en': 'Releasing',
    },
    'status_finished': {
      'kk': 'Аяқталған',
      'ru': 'Завершён',
      'en': 'Finished',
    },
    'status_not_yet_released': {
      'kk': 'Жақында',
      'ru': 'Анонс',
      'en': 'Upcoming',
    },
    'status_cancelled': {
      'kk': 'Тоқтатылған',
      'ru': 'Отменён',
      'en': 'Cancelled',
    },
    'status_hiatus': {
      'kk': 'Үзілісте',
      'ru': 'На паузе',
      'en': 'On Hiatus',
    },
    'unit_min': {
      'kk': 'мин',
      'ru': 'мин',
      'en': 'min',
    },
    'unit_episode': {
      'kk': 'серия',
      'ru': 'серия',
      'en': 'episode',
    },
    'anime_default_genre': {
      'kk': 'Аниме',
      'ru': 'Аниме',
      'en': 'Anime',
    },
    'no_description': {
      'kk': 'Сипаттамасы жоқ.',
      'ru': 'Описание отсутствует.',
      'en': 'No description available.',
    },

    // ── Anime Detail Screen ──
    'title_episodes': {
      'kk': 'Бөлімдер',
      'ru': 'Серии',
      'en': 'Episodes',
    },
    'title_season': {
      'kk': 'маусым',
      'ru': 'сезон',
      'en': 'season',
    },
    'tab_details': {
      'kk': 'Мәліметтер',
      'ru': 'Детали',
      'en': 'Details',
    },
    'related_releases': {
      'kk': 'Байланысты релиздер',
      'ru': 'Связанные релизы',
      'en': 'Related Releases',
    },
    'no_episodes_available': {
      'kk': 'Бұл аниме бойынша бөлімдер тізімі әзірге жоқ',
      'ru': 'Список серий для этого аниме пока недоступен',
      'en': 'No episodes available for this anime yet',
    },
    'detail_format': {
      'kk': 'Аниме форматы',
      'ru': 'Формат аниме',
      'en': 'Anime Format',
    },
    'detail_duration': {
      'kk': 'Көру ұзақтығы',
      'ru': 'Длительность',
      'en': 'Duration',
    },
    'detail_release_year': {
      'kk': 'Шыққан жылы',
      'ru': 'Год выхода',
      'en': 'Release Year',
    },
    'detail_unknown': {
      'kk': 'Белгісіз',
      'ru': 'Неизвестно',
      'en': 'Unknown',
    },
    'detail_episode_count': {
      'kk': 'Бөлімдер саны',
      'ru': 'Количество серий',
      'en': 'Episodes',
    },
    'detail_studio': {
      'kk': 'Анимация студиясы',
      'ru': 'Студия анимации',
      'en': 'Animation Studio',
    },
    'detail_status': {
      'kk': 'Ағымдағы мәртебесі',
      'ru': 'Текущий статус',
      'en': 'Current Status',
    },
    'episode_item_title': {
      'kk': '{num}-бөлім',
      'ru': 'Серия {num}',
      'en': 'Episode {num}',
    },
    'episode_badge_short': {
      'kk': '{num}-серия',
      'ru': '{num} серия',
      'en': 'Ep {num}',
    },
    'select_season_title': {
      'kk': 'Маусымды таңдау',
      'ru': 'Выбрать сезон',
      'en': 'Select Season',
    },
    'season_label_num': {
      'kk': '{num}-маусым',
      'ru': 'Сезон {num}',
      'en': 'Season {num}',
    },
    'btn_watch_movie': {
      'kk': 'Фильмді көру',
      'ru': 'Смотреть фильм',
      'en': 'Watch Movie',
    },
    'episode_download_started_toast': {
      'kk': '{num}-бөлім офлайн көруге жүктелуде…',
      'ru': 'Серия {num} загружается для офлайн-просмотра…',
      'en': 'Episode {num} downloading for offline viewing…',
    },
    'episode_download_removed_toast': {
      'kk': '{num}-бөлім жүктеулерден өшірілді',
      'ru': 'Серия {num} удалена из загрузок',
      'en': 'Episode {num} removed from downloads',
    },
    'saved_added_toast': {
      'kk': '«{title}» сақталғандарға қосылды',
      'ru': '«{title}» добавлено в избранное',
      'en': '"{title}" added to Saved',
    },
    'saved_removed_toast': {
      'kk': '«{title}» сақталғандардан өшірілді',
      'ru': '«{title}» удалено из избранного',
      'en': '"{title}" removed from Saved',
    },

    // ── Video Player & Video Search Status ──
    'status_searching_anilibria': {
      'kk': 'AniLibria іздеп жатыр...',
      'ru': 'Поиск в AniLibria...',
      'en': 'Searching AniLibria...',
    },
    'status_checking_jikan': {
      'kk': 'Jikan тексеріп жатыр...',
      'ru': 'Проверка Jikan...',
      'en': 'Checking Jikan...',
    },
    'status_searching_consumet': {
      'kk': 'Consumet іздеп жатыр...',
      'ru': 'Поиск в Consumet...',
      'en': 'Searching Consumet...',
    },
    'status_checking_other_source': {
      'kk': 'Басқа көзді тексеріп жатыр...',
      'ru': 'Проверка другого источника...',
      'en': 'Checking another source...',
    },
    'status_searching_kodik': {
      'kk': 'Kodik іздеп жатыр...',
      'ru': 'Поиск в Kodik...',
      'en': 'Searching Kodik...',
    },
    'status_searching_anitaku': {
      'kk': 'Anitaku іздеп жатыр...',
      'ru': 'Поиск в Anitaku...',
      'en': 'Searching Anitaku...',
    },
    'status_loading_stream': {
      'kk': 'Ағынды жүктеп жатыр...',
      'ru': 'Загрузка потока...',
      'en': 'Loading stream...',
    },
    'player_anime_unavailable': {
      'kk': 'Бұл аниме қолжетімсіз',
      'ru': 'Это аниме недоступно',
      'en': 'This anime is unavailable',
    },
    'player_episode_unavailable': {
      'kk': 'Бұл серия әзірге жоқ',
      'ru': 'Эта серия пока недоступна',
      'en': 'This episode is not available yet',
    },
    'player_playback_speed': {
      'kk': 'Ойнату жылдамдығы',
      'ru': 'Скорость воспроизведения',
      'en': 'Playback Speed',
    },
    'player_settings_title': {
      'kk': 'Ойнатқыш баптаулары',
      'ru': 'Настройки плеера',
      'en': 'Player Settings',
    },
    'player_video_quality': {
      'kk': 'Бейне сапасы',
      'ru': 'Качество видео',
      'en': 'Video Quality',
    },
    'player_quality_auto': {
      'kk': 'Авто',
      'ru': 'Авто',
      'en': 'Auto',
    },
    'player_subtitles_audio': {
      'kk': 'Субтитрлер мен дыбыс',
      'ru': 'Субтитры и озвучка',
      'en': 'Subtitles & Audio',
    },
    'player_audio_lang_label': {
      'kk': 'Дыбыстама / Тіл',
      'ru': 'Озвучка / Язык',
      'en': 'Audio / Language',
    },
    'player_audio_lang_value': {
      'kk': 'Жапонша (Оригинал) • Субтитр',
      'ru': 'Японский (Оригинал) • Субтитры',
      'en': 'Japanese (Original) • Subtitles',
    },
    'player_episode_list': {
      'kk': 'Бөлім тізімі',
      'ru': 'Список серий',
      'en': 'Episode List',
    },
    'player_next_episode': {
      'kk': 'Келесі бөлім',
      'ru': 'Следующая серия',
      'en': 'Next Episode',
    },
    'player_skip_opening': {
      'kk': 'Опенингті өткізу ⏭',
      'ru': 'Пропустить опенинг ⏭',
      'en': 'Skip Opening ⏭',
    },
    'player_next_episode_btn': {
      'kk': 'Келесі серия ({num}-бөлім) ⏭',
      'ru': 'Следующая серия ({num} эп.) ⏭',
      'en': 'Next Episode (Ep {num}) ⏭',
    },
    'player_skip_opening_85': {
      'kk': 'Опенингті өткізу (+85с)',
      'ru': 'Пропустить опенинг (+85с)',
      'en': 'Skip Intro (+85s)',
    },
    'player_next_episode_countdown': {
      'kk': 'Келесі серия ({sec}...)',
      'ru': 'Следующая серия ({sec}...)',
      'en': 'Next Episode ({sec}...)',
    },
    'player_prev_episode': {
      'kk': 'Алдыңғы бөлім',
      'ru': 'Предыдущая серия',
      'en': 'Previous Episode',
    },
    'player_now_playing': {
      'kk': 'Ойнатылуда',
      'ru': 'Сейчас играет',
      'en': 'Now Playing',
    },
    'player_rewind_10': {
      'kk': '10 секунд артқа',
      'ru': 'На 10 секунд назад',
      'en': 'Rewind 10 seconds',
    },
    'player_forward_10': {
      'kk': '10 секунд алға',
      'ru': 'На 10 секунд вперёд',
      'en': 'Forward 10 seconds',
    },
    'player_play_pause': {
      'kk': 'Ойнату / Пауза',
      'ru': 'Воспроизведение / Пауза',
      'en': 'Play / Pause',
    },
    'player_region_blocked': {
      'kk': 'Бұл аниме сіздің аймағыңызда қолжетімсіз',
      'ru': 'Это аниме недоступно в вашем регионе',
      'en': 'This anime is unavailable in your region',
    },
    'player_switching_to': {
      'kk': '{target} қосылуда...',
      'ru': 'Переключение на {target}...',
      'en': 'Switching to {target}...',
    },
    'player_playing_source': {
      'kk': 'Ойнатылуда: {source}',
      'ru': 'Воспроизведение: {source}',
      'en': 'Playing: {source}',
    },
    'player_failed_switch_audio': {
      'kk': 'Дыбыс көзін ауыстыру сәтсіз аяқталды',
      'ru': 'Не удалось переключить источник звука',
      'en': 'Failed to switch audio source',
    },
    'player_failed_switch_quality': {
      'kk': 'Сапаны ауыстыру сәтсіз аяқталды',
      'ru': 'Не удалось изменить качество',
      'en': 'Failed to switch quality',
    },
    'player_subtitles_label': {
      'kk': 'Субтитрлер',
      'ru': 'Субтитры',
      'en': 'Subtitles',
    },
    'player_subtitles_off': {
      'kk': 'Өшірулі',
      'ru': 'Выкл',
      'en': 'Off',
    },
    'player_cast_tooltip': {
      'kk': 'Трансляция',
      'ru': 'Трансляция',
      'en': 'Cast',
    },
    'player_coming_soon': {
      'kk': 'Жақында қосылады',
      'ru': 'Скоро появится',
      'en': 'Coming soon',
    },
    'player_portrait_tooltip': {
      'kk': 'Тік экран',
      'ru': 'Портретный режим',
      'en': 'Portrait',
    },
    'player_fullscreen_tooltip': {
      'kk': 'Толық экран',
      'ru': 'Полный экран',
      'en': 'Fullscreen',
    },
    'player_ep_short': {
      'kk': '{num}-бөлім',
      'ru': 'Сер. {num}',
      'en': 'EP {num}',
    },
    'player_loading_video': {
      'kk': 'Видео жүктелуде...',
      'ru': 'Видео загружается...',
      'en': 'Loading video...',
    },
    'player_audio_unavailable_for_episode': {
      'kk': 'Бұл дыбыстама осы бөлім үшін қолжетімсіз',
      'ru': 'Эта озвучка недоступна для этой серии',
      'en': 'This audio is not available for this episode',
    },
    'player_fallback_banner': {
      'kk': 'Таңдалған {preferred} қолжетімсіз. Қазір қосылды: {current}',
      'ru': 'Озвучка {preferred} недоступна. Включена: {current}',
      'en': '{preferred} was unavailable. Playing: {current}',
    },
    'source_status_missing': {
      'kk': 'Бұл бөлім жоқ',
      'ru': 'Нет этой серии',
      'en': 'Episode missing',
    },
    'source_status_unavailable': {
      'kk': 'Қолжетімсіз',
      'ru': 'Недоступно',
      'en': 'Unavailable',
    },
    'source_anilibria_ru': {
      'kk': 'Орысша (AniLibria)',
      'ru': 'Русский (AniLibria)',
      'en': 'Russian (AniLibria)',
    },
    'source_consumet_ja': {
      'kk': 'Жапонша • Субтитр',
      'ru': 'Японский • Субтитры',
      'en': 'Japanese • Sub',
    },
    'source_consumet_en': {
      'kk': 'Ағылшынша (Dub)',
      'ru': 'Английский (Dub)',
      'en': 'English • Dub',
    },
    'audio_opt_anilibria': {
      'kk': 'AniLibria (RU, студиялық)',
      'ru': 'AniLibria (RU, студийный)',
      'en': 'AniLibria (RU, studio dub)',
    },
    'audio_opt_animevost': {
      'kk': 'AnimeVost (RU озвучка)',
      'ru': 'AnimeVost (RU озвучка)',
      'en': 'AnimeVost (RU dub)',
    },
    'audio_opt_kodik': {
      'kk': 'DreamCast / Kodik (RU)',
      'ru': 'DreamCast / Kodik (RU)',
      'en': 'DreamCast / Kodik (RU alt dub)',
    },
    'audio_opt_subtitles': {
      'kk': 'Субтитрлер (Түпнұсқа + субтитр)',
      'ru': 'Субтитры (Оригинал + субтитры)',
      'en': 'Subtitles (Original + subs)',
    },
    'audio_opt_english_dub': {
      'kk': 'English Dub (Ағылшынша)',
      'ru': 'English Dub (Английский)',
      'en': 'English Dub',
    },
    'audio_opt_japanese_original': {
      'kk': 'Жапонша (Түпнұсқа дыбыс)',
      'ru': 'Японский (Оригинал)',
      'en': 'Japanese Original',
    },
    'audio_status_server_unreachable': {
      'kk': 'Сервер қолжетімсіз',
      'ru': 'Сервер недоступен',
      'en': 'Server unreachable',
    },

    // ── Saved Screen ──
    'saved_clear_title': {
      'kk': 'Тізімді тазарту',
      'ru': 'Очистить список',
      'en': 'Clear List',
    },
    'saved_clear_confirm': {
      'kk': 'Барлық сақталған анимелер тізімнен өшіріледі.',
      'ru': 'Все сохранённые аниме будут удалены из списка.',
      'en': 'All saved anime will be removed from your list.',
    },
    'saved_empty_title': {
      'kk': 'Сақталғандар тізімі бос',
      'ru': 'Список избранного пуст',
      'en': 'Your Saved list is empty',
    },
    'saved_empty_subtitle': {
      'kk': 'Ұнаған анимелерді осында сақтап қойыңыз',
      'ru': 'Сохраняйте понравившиеся аниме здесь',
      'en': 'Save your favorite anime here to watch later',
    },
    'saved_remove_tooltip': {
      'kk': 'Сақталғандардан өшіру',
      'ru': 'Удалить из избранного',
      'en': 'Remove from Saved',
    },

    // ── Profile / Settings Screen ──
    'menu_media_activity': {
      'kk': 'МЕДИА ЖӘНЕ БЕЛСЕНДІЛІК',
      'ru': 'МЕДИА И АКТИВНОСТЬ',
      'en': 'MEDIA & ACTIVITY',
    },
    'menu_settings_interface': {
      'kk': 'БАПТАУЛАР МЕН ИНТЕРФЕЙС',
      'ru': 'НАСТРОЙКИ И ИНТЕРФЕЙС',
      'en': 'SETTINGS & INTERFACE',
    },
    'app_language': {
      'kk': 'Қосымша тілі',
      'ru': 'Язык приложения',
      'en': 'App language',
    },
    'menu_language': {
      'kk': 'Қосымша тілі',
      'ru': 'Язык приложения',
      'en': 'App language',
    },
    'menu_language_sub': {
      'kk': 'Мәзір мен интерфейс тілі',
      'ru': 'Язык меню и интерфейса',
      'en': 'Menu and interface language',
    },
    'lang_option_kk': {
      'kk': 'Қазақша',
      'ru': 'Қазақша',
      'en': 'Қазақша',
    },
    'lang_option_ru': {
      'kk': 'Русский',
      'ru': 'Русский',
      'en': 'Русский',
    },
    'lang_option_en': {
      'kk': 'English',
      'ru': 'English',
      'en': 'English',
    },
    'lang_kk': {
      'kk': 'Қазақша',
      'ru': 'Қазақша',
      'en': 'Қазақша',
    },
    'lang_ru': {
      'kk': 'Русский',
      'ru': 'Русский',
      'en': 'Русский',
    },
    'lang_en': {
      'kk': 'English',
      'ru': 'English',
      'en': 'English',
    },
    'lang_sheet_title': {
      'kk': 'Қосымша тілі',
      'ru': 'Язык приложения',
      'en': 'App language',
    },
    'lang_sheet_subtitle': {
      'kk': 'Қосымшаның интерфейс тілін ауыстыру',
      'ru': 'Переключить язык интерфейса приложения',
      'en': 'Switch application interface language',
    },
    'lang_changed_toast': {
      'kk': 'Тіл ауыстырылды: {lang}',
      'ru': 'Язык изменён: {lang}',
      'en': 'Language changed: {lang}',
    },
    'settings_app_subtitle': {
      'kk': 'Аниме көру қосымшасы',
      'ru': 'Приложение для просмотра аниме',
      'en': 'Anime streaming application',
    },
    'menu_downloads': {
      'kk': 'Жүктелгендер',
      'ru': 'Загрузки',
      'en': 'Downloads',
    },
    'badge_coming_soon': {
      'kk': 'Жақында',
      'ru': 'Скоро',
      'en': 'Soon',
    },
    'menu_downloads_sub': {
      'kk': 'Сақталған бөлімдерді интернетсіз көру',
      'ru': 'Просмотр сохранённых серий без интернета',
      'en': 'Watch saved episodes offline',
    },
    'menu_notifications': {
      'kk': 'Хабарландырулар',
      'ru': 'Уведомления',
      'en': 'Notifications',
    },
    'menu_notifications_sub': {
      'kk': 'Жаңа бөлімдер туралы ескертулер',
      'ru': 'Оповещения о выходе новых серий',
      'en': 'Alerts about new episodes',
    },
    'menu_saved_anime': {
      'kk': 'Сақталған анимелер',
      'ru': 'Сохранённые аниме',
      'en': 'Saved Anime',
    },
    'menu_saved_anime_sub': {
      'kk': 'Таңдаулы тізімге жылдам өту',
      'ru': 'Быстрый переход к списку избранного',
      'en': 'Quick access to your favorites list',
    },
    'menu_video_quality': {
      'kk': 'Бейне сапасы',
      'ru': 'Качество видео',
      'en': 'Video Quality',
    },
    'quality_select_title': {
      'kk': 'Бейне сапасын таңдаңыз',
      'ru': 'Выберите качество видео',
      'en': 'Select Video Quality',
    },
    'quality_auto_1080': {
      'kk': 'Автоматты (1080p Full HD)',
      'ru': 'Автоматически (1080p Full HD)',
      'en': 'Auto (1080p Full HD)',
    },
    'quality_1080': {
      'kk': '1080p Full HD (Жоғары сапа)',
      'ru': '1080p Full HD (Высокое качество)',
      'en': '1080p Full HD (High Quality)',
    },
    'quality_720': {
      'kk': '720p HD (Трафикті үнемдеу)',
      'ru': '720p HD (Экономия трафика)',
      'en': '720p HD (Data Saver)',
    },
    'quality_480': {
      'kk': '480p SD (Баяу интернет үшін)',
      'ru': '480p SD (Для медленного интернета)',
      'en': '480p SD (Slow Connection)',
    },
    'menu_clear_cache': {
      'kk': 'Кэшті тазарту',
      'ru': 'Очистить кэш',
      'en': 'Clear Cache',
    },
    'menu_clear_cache_sub': {
      'kk': 'Уақытша суреттер мен деректерді босату',
      'ru': 'Освободить временные изображения и данные',
      'en': 'Free up temporary images and data',
    },
    'cache_cleared_toast': {
      'kk': 'Кэш сәтті тазартылды',
      'ru': 'Кэш успешно очищен',
      'en': 'Cache cleared successfully',
    },
    'menu_dark_mode': {
      'kk': 'Түнгі тақырып',
      'ru': 'Тёмная тема',
      'en': 'Dark Theme',
    },
    'menu_watch_history': {
      'kk': 'Көру тарихы',
      'ru': 'История просмотров',
      'en': 'Watch History',
    },
    'profile_guest_name': {
      'kk': 'Аниме сүйер қауым',
      'ru': 'Любитель аниме',
      'en': 'Anime Fan',
    },
    'profile_stat_watched': {
      'kk': 'Көрілді',
      'ru': 'Просмотрено',
      'en': 'Watched',
    },
    'profile_stat_saved': {
      'kk': 'Сақталды',
      'ru': 'Сохранено',
      'en': 'Saved',
    },
    'profile_stat_downloaded': {
      'kk': 'Жүктелді',
      'ru': 'Скачано',
      'en': 'Downloaded',
    },
    'profile_stat_planned': {
      'kk': 'Жоспарда',
      'ru': 'В планах',
      'en': 'Planned',
    },
    'profile_stat_mean_score': {
      'kk': 'Орташа баға',
      'ru': 'Средний балл',
      'en': 'Mean Score',
    },
    'profile_logout': {
      'kk': 'Есептік жазбадан шығу',
      'ru': 'Выйти из аккаунта',
      'en': 'Log Out',
    },
    'menu_watch_history_sub': {
      'kk': 'Jikan API тізімімен синхрондалған',
      'ru': 'Синхронизировано со списком Jikan API',
      'en': 'Synced with Jikan API list',
    },
    'menu_open': {
      'kk': 'Ашу',
      'ru': 'Открыть',
      'en': 'Open',
    },
    'menu_watch_history_toast': {
      'kk': 'Көру тарихы ашылуда…',
      'ru': 'Открытие истории просмотров…',
      'en': 'Opening watch history…',
    },
    'menu_downloads_count_sub': {
      'kk': '12 серия сақталған • 4.8 GB',
      'ru': '12 серий сохранено • 4.8 GB',
      'en': '12 episodes saved • 4.8 GB',
    },
    'menu_saved_anime_lists_sub': {
      'kk': '«Көру жоспарда» және «Ұнайтындар»',
      'ru': '«В планах» и «Избранное»',
      'en': '"Plan to Watch" & "Favorites"',
    },
    'menu_saved_anime_toast': {
      'kk': 'Сақталған анимелер бөлімі',
      'ru': 'Раздел сохранённых аниме',
      'en': 'Saved anime section',
    },
    'menu_video_quality_sub': {
      'kk': 'Wi-Fi және ұялы байланыс',
      'ru': 'Wi-Fi и мобильная сеть',
      'en': 'Wi-Fi and mobile data',
    },
    'menu_video_quality_toast': {
      'kk': 'Ағымдағы бейне сапасы: 4K Ultra HD',
      'ru': 'Текущее качество видео: 4K Ultra HD',
      'en': 'Current video quality: 4K Ultra HD',
    },
    'menu_notifications_ep_sub': {
      'kk': 'Жаңа эпизодтар мен дубляждар',
      'ru': 'Новые серии и озвучка',
      'en': 'New episodes and dubs',
    },
    'status_enabled': {
      'kk': 'Қосулы',
      'ru': 'Включено',
      'en': 'Enabled',
    },
    'menu_notifications_toast': {
      'kk': 'Хабарландырулар қосулы',
      'ru': 'Уведомления включены',
      'en': 'Notifications enabled',
    },
    'menu_support_legal': {
      'kk': 'ҚОЛДАУ ЖӘНЕ ЗАҢДЫ АҚПАРАТ',
      'ru': 'ПОДДЕРЖКА И ПРАВОВАЯ ИНФОРМАЦИЯ',
      'en': 'SUPPORT & LEGAL',
    },
    'menu_help_faq': {
      'kk': 'Анықтама орталығы & FAQ',
      'ru': 'Справочный центр и FAQ',
      'en': 'Help Center & FAQ',
    },
    'menu_privacy_security': {
      'kk': 'Құпиялылық және Қауіпсіздік',
      'ru': 'Конфиденциальность и безопасность',
      'en': 'Privacy & Security',
    },
    'menu_privacy_security_toast': {
      'kk': 'Құпиялылық және Қауіпсіздік саясаты',
      'ru': 'Политика конфиденциальности и безопасности',
      'en': 'Privacy & Security Policy',
    },
    'profile_user_name': {
      'kk': 'Алихан Нұрлан',
      'ru': 'Алихан Нурлан',
      'en': 'Alikhan Nurlan',
    },
    'profile_online_location': {
      'kk': 'Жүйеде • Қазақстан, Алматы',
      'ru': 'В сети • Казахстан, Алматы',
      'en': 'Online • Almaty, Kazakhstan',
    },
    'profile_quote': {
      'kk':
          '«Егер жеңіске жетпесең, өлесің. Жеңсең — өмір сүресің. Күреспесең, жеңе алмайсың!» ⚔️',
      'ru':
          '«Если не победишь — умрёшь. Победишь — будешь жить. Не будешь бороться — не победишь!» ⚔️',
      'en':
          '"If you win, you live. If you lose, you die. If you don\'t fight, you can\'t win!" ⚔️',
    },
    'profile_stat_comments': {
      'kk': 'Пікір',
      'ru': 'Отзывов',
      'en': 'Reviews',
    },
    'profile_vip_badge': {
      'kk': 'VIP МҮШЕЛІК',
      'ru': 'VIP ПОДПИСКА',
      'en': 'VIP MEMBER',
    },
    'profile_vip_until': {
      'kk': '30 мамырға дейін',
      'ru': 'До 30 мая',
      'en': 'Until May 30',
    },
    'profile_vip_title': {
      'kk': 'Arigato Premium белсенді',
      'ru': 'Arigato Premium активен',
      'en': 'Arigato Premium Active',
    },
    'profile_vip_desc': {
      'kk':
          '4K Ultra HD сапа, жарнамасыз көру және қазақша дубляжды 24 сағат бұрын көру құқығы.',
      'ru':
          'Качество 4K Ultra HD, просмотр без рекламы и ранний доступ к озвучке за 24 часа.',
      'en':
          '4K Ultra HD quality, ad-free viewing, and 24-hour early access to dubbed episodes.',
    },
    'profile_vip_plan': {
      'kk': 'Тариф: Жылдық жазылым',
      'ru': 'Тариф: Годовая подписка',
      'en': 'Plan: Annual Subscription',
    },
    'profile_vip_manage': {
      'kk': 'Басқару',
      'ru': 'Управление',
      'en': 'Manage',
    },
    'profile_vip_manage_toast': {
      'kk': 'Arigato Premium жазылымын басқару',
      'ru': 'Управление подпиской Arigato Premium',
      'en': 'Manage Arigato Premium subscription',
    },
    'profile_footer_copyright': {
      'kk': 'Arigato Play KZ © 2026. Барлық құқықтар қорғалған.',
      'ru': 'Arigato Play KZ © 2026. Все права защищены.',
      'en': 'Arigato Play KZ © 2026. All rights reserved.',
    },
    'profile_footer_tagline': {
      'kk': 'Қазақ тіліндегі премиум аниме дубляжы',
      'ru': 'Премиум аниме-стриминг и дубляж',
      'en': 'Premium anime streaming & dubbing',
    },

    // ── Downloads Screen ──
    'downloads_title': {
      'kk': 'Офлайн жүктеулер',
      'ru': 'Офлайн загрузки',
      'en': 'Offline Downloads',
    },
    'downloads_storage_title': {
      'kk': 'Құрылғы жады',
      'ru': 'Память устройства',
      'en': 'Device Storage',
    },
    'downloads_free_space': {
      'kk': 'Бос орын: 44.8 ГБ',
      'ru': 'Свободно: 44.8 ГБ',
      'en': 'Free space: 44.8 GB',
    },
    'downloads_used_space': {
      'kk': 'Жүктелгендер (1.42 ГБ)',
      'ru': 'Загружено (1.42 ГБ)',
      'en': 'Downloaded (1.42 GB)',
    },
    'downloads_other_space': {
      'kk': 'Басқа деректер',
      'ru': 'Другие данные',
      'en': 'Other data',
    },
    'downloads_in_progress': {
      'kk': 'Жүктеліп жатыр',
      'ru': 'Загружается',
      'en': 'Downloading',
    },
    'downloads_completed_section': {
      'kk': 'Жүктелген анимелер',
      'ru': 'Загруженные аниме',
      'en': 'Downloaded Anime',
    },
    'downloads_clear_all': {
      'kk': 'Тізімді тазалау',
      'ru': 'Очистить список',
      'en': 'Clear All',
    },
    'downloads_cleared_toast': {
      'kk': 'Жүктелгендер тазартылды',
      'ru': 'Загрузки очищены',
      'en': 'Downloads cleared',
    },
    'downloads_empty_title': {
      'kk': 'Жүктелген бөлімдер жоқ',
      'ru': 'Нет загруженных серий',
      'en': 'No downloaded episodes',
    },
    'downloads_empty_subtitle': {
      'kk': 'Аниме бетіндегі жүктеу батырмасын басып,\nинтернетсіз көру үшін сақтап алыңыз.',
      'ru': 'Нажмите кнопку загрузки на странице аниме,\nчтобы сохранить серии для просмотра без интернета.',
      'en': 'Tap the download button on an anime page\nto save episodes for offline viewing.',
    },
    'downloads_paused': {
      'kk': 'Тоқтатылды',
      'ru': 'Приостановлено',
      'en': 'Paused',
    },
    'downloads_deleted_toast': {
      'kk': '«{title}» өшірілді',
      'ru': '«{title}» удалено',
      'en': '"{title}" deleted',
    },
    'downloads_playing_toast': {
      'kk': 'Офлайн ойнатылуда: {title}',
      'ru': 'Офлайн воспроизведение: {title}',
      'en': 'Playing offline: {title}',
    },

    // ── Notifications Screen ──
    'notifications_mark_read': {
      'kk': 'Оқылды',
      'ru': 'Прочитано',
      'en': 'Mark Read',
    },
    'notifications_all_read_toast': {
      'kk': 'Барлық хабарламалар оқылды деп белгіленді',
      'ru': 'Все уведомления отмечены как прочитанные',
      'en': 'All notifications marked as read',
    },
    'notifications_tab_all': {
      'kk': 'Барлығы',
      'ru': 'Все',
      'en': 'All',
    },
    'notifications_tab_episodes': {
      'kk': 'Жаңа бөлімдер',
      'ru': 'Новые серии',
      'en': 'New Episodes',
    },
    'notifications_tab_system': {
      'kk': 'Жүйелік',
      'ru': 'Системные',
      'en': 'System',
    },
    'notifications_empty_title': {
      'kk': 'Әзірге хабарландыру жоқ',
      'ru': 'Пока нет уведомлений',
      'en': 'No notifications yet',
    },
    'notifications_empty_subtitle': {
      'kk': 'Сақталған онгоинг анимелердің жаңа сериялары туралы хабарламалар осында шығады',
      'ru': 'Здесь появятся уведомления о новых сериях избранных онгоингов',
      'en': 'New episode alerts for saved ongoing anime will appear here',
    },

    // ── Header / Cast / Placeholder / Widgets ──
    'cast_title': {
      'kk': 'Трансляциялау (Cast)',
      'ru': 'Трансляция (Cast)',
      'en': 'Cast to Device',
    },
    'cast_snackbar': {
      'kk': 'Теледидарға трансляциялау (Cast)…',
      'ru': 'Трансляция на телевизор (Cast)…',
      'en': 'Casting to TV…',
    },
    'cast_searching_devices': {
      'kk': 'Жақын құрылғыларды іздеу...',
      'ru': 'Поиск ближайших устройств...',
      'en': 'Searching for nearby devices...',
    },
    'cast_checking_wifi': {
      'kk': 'Wi-Fi желісі тексерілуде',
      'ru': 'Проверка сети Wi-Fi',
      'en': 'Checking Wi-Fi network',
    },
    'cast_search_started': {
      'kk': 'Құрылғыларды іздеу қосылды',
      'ru': 'Поиск устройств запущен',
      'en': 'Device search started',
    },
    'cast_connecting_to': {
      'kk': '«{device}» құрылғысына қосылуда…',
      'ru': 'Подключение к «{device}»…',
      'en': 'Connecting to "{device}"…',
    },
    'tooltip_downloads': {
      'kk': 'Жүктеулер',
      'ru': 'Загрузки',
      'en': 'Downloads',
    },
    'tooltip_profile': {
      'kk': 'Профиль',
      'ru': 'Профиль',
      'en': 'Profile',
    },
    'placeholder_coming_soon': {
      'kk': 'Бұл бөлім жақында қолжетімді болады',
      'ru': 'Этот раздел скоро будет доступен',
      'en': 'This section will be available soon',
    },

    // ── Welcome / Login / Onboarding Screens ──
    'welcome_badge': {
      'kk': 'ҚАЗАҚСТАНДАҒЫ №1 АНИМЕ ПЛАТФОРМА',
      'ru': 'АНИМЕ-ПЛАТФОРМА №1 В КАЗАХСТАНЕ',
      'en': '#1 ANIME PLATFORM IN KAZAKHSTAN',
    },
    'welcome_title': {
      'kk': 'Сүйікті анимеңіз — өз тіліңізде',
      'ru': 'Любимое аниме — на вашем языке',
      'en': 'Your Favorite Anime — In Your Language',
    },
    'welcome_subtitle': {
      'kk': 'Жоғары сападағы мыңдаған аниме бөлімдерін жарнамасыз, кез келген құрылғыдан тамашалаңыз.',
      'ru': 'Смотрите тысячи серий аниме в высоком качестве без рекламы на любом устройстве.',
      'en': 'Watch thousands of anime episodes in high quality, ad-free, on any device.',
    },
    'welcome_start_btn': {
      'kk': 'Бастау',
      'ru': 'Начать',
      'en': 'Get Started',
    },
    'welcome_have_account': {
      'kk': 'Менде аккаунт бар',
      'ru': 'У меня уже есть аккаунт',
      'en': 'I already have an account',
    },
    'login_title': {
      'kk': 'Қайта оралуыңызбен!',
      'ru': 'С возвращением!',
      'en': 'Welcome Back!',
    },
    'login_subtitle': {
      'kk': 'Көруді жалғастыру үшін аккаунтыңызға кіріңіз',
      'ru': 'Войдите в аккаунт, чтобы продолжить просмотр',
      'en': 'Sign in to your account to continue watching',
    },
    'login_email_label': {
      'kk': 'Электронды пошта',
      'ru': 'Электронная почта',
      'en': 'Email',
    },
    'login_password_label': {
      'kk': 'Құпиясөз',
      'ru': 'Пароль',
      'en': 'Password',
    },
    'login_forgot_password': {
      'kk': 'Құпиясөзді ұмыттыңыз ба?',
      'ru': 'Забыли пароль?',
      'en': 'Forgot password?',
    },
    'login_submit_btn': {
      'kk': 'Кіру',
      'ru': 'Войти',
      'en': 'Sign In',
    },
    'onboarding_continue': {
      'kk': 'Жалғастыру',
      'ru': 'Продолжить',
      'en': 'Continue',
    },

    // ── Extended Notifications Screen ──
    'notifications_tab_alerts': {
      'kk': 'Ескертулер',
      'ru': 'Напоминания',
      'en': 'Alerts',
    },
    'notifications_section_today': {
      'kk': 'БҮГІН',
      'ru': 'СЕГОДНЯ',
      'en': 'TODAY',
    },
    'notifications_section_yesterday': {
      'kk': 'КЕШЕ',
      'ru': 'ВЧЕРА',
      'en': 'YESTERDAY',
    },
    'notifications_section_week': {
      'kk': 'ОСЫ АПТАДА',
      'ru': 'НА ЭТОЙ НЕДЕЛЕ',
      'en': 'THIS WEEK',
    },
    'notifications_count_label': {
      'kk': '{count} хабарлама',
      'ru': '{count} уведомлений',
      'en': '{count} notifications',
    },
    'notifications_summary_title': {
      'kk': 'Жаңа хабарландырулар',
      'ru': 'Новые уведомления',
      'en': 'New Notifications',
    },
    'notifications_summary_subtitle': {
      'kk': 'Бүгінге 3 маңызды жаңарту бар',
      'ru': 'Сегодня 3 важных обновления',
      'en': '3 important updates today',
    },
    'notifications_cleared_toast': {
      'kk': 'Жаңа хабарландырулар тазартылды',
      'ru': 'Новые уведомления очищены',
      'en': 'New notifications cleared',
    },
    'notifications_tag_new_ep': {
      'kk': 'ЖАҢА ЭПИЗОД',
      'ru': 'НОВАЯ СЕРИЯ',
      'en': 'NEW EPISODE',
    },
    'notifications_time_15m': {
      'kk': '15 мин бұрын',
      'ru': '15 мин назад',
      'en': '15 min ago',
    },
    'notifications_desc_new_ep': {
      'kk': 'Жаңа бөлім жоғары сапада шықты! Дәл қазір көріңіз.',
      'ru': 'Новая серия вышла в высоком качестве! Смотрите прямо сейчас.',
      'en': 'New episode is out in high quality! Watch right now.',
    },
    'notifications_badge_new_ep': {
      'kk': 'Жаңа бөлім',
      'ru': 'Новая серия',
      'en': 'New episode',
    },
    'notifications_tag_trailer': {
      'kk': 'ТРЕЙЛЕР',
      'ru': 'ТРЕЙЛЕР',
      'en': 'TRAILER',
    },
    'notifications_time_2h': {
      'kk': '2 сағ бұрын',
      'ru': '2 ч назад',
      'en': '2h ago',
    },
    'notifications_desc_trailer': {
      'kk': 'Жаңа трейлер қосылды. Премьера жақында!',
      'ru': 'Добавлен новый трейлер. Премьера скоро!',
      'en': 'New trailer added. Premiere coming soon!',
    },
    'notifications_tag_top_rating': {
      'kk': 'ТОП РЕЙТИНГ',
      'ru': 'ТОП РЕЙТИНГ',
      'en': 'TOP RATED',
    },
    'notifications_time_5h': {
      'kk': '5 сағ бұрын',
      'ru': '5 ч назад',
      'en': '5h ago',
    },
    'notifications_desc_schedule': {
      'kk': 'Жаңа эпизоды бүгін кесте бойынша жарияланды.',
      'ru': 'Новая серия опубликована сегодня по расписанию.',
      'en': 'New episode published today on schedule.',
    },
    'notifications_tag_premium': {
      'kk': 'ПРЕМИУМ',
      'ru': 'ПРЕМИУМ',
      'en': 'PREMIUM',
    },
    'notifications_time_yesterday_1': {
      'kk': 'Кеше, 18:30',
      'ru': 'Вчера, 18:30',
      'en': 'Yesterday, 18:30',
    },
    'notifications_title_premium': {
      'kk': 'Жүйелік хабарлама: Arigato Premium',
      'ru': 'Системное уведомление: Arigato Premium',
      'en': 'System Notice: Arigato Premium',
    },
    'notifications_desc_premium': {
      'kk': 'Сіздің жазылымыңыз сәтті ұзартылды. Барлық анимелер 4K сапада қолжетімді.',
      'ru': 'Ваша подписка успешно продлена. Все аниме доступны в 4K качестве.',
      'en': 'Your subscription was renewed. All anime are available in 4K quality.',
    },
    'notifications_tag_featured': {
      'kk': 'ТАҢДАУЛЫ',
      'ru': 'ИЗБРАННОЕ',
      'en': 'FEATURED',
    },
    'notifications_time_yesterday_2': {
      'kk': 'Кеше, 14:15',
      'ru': 'Вчера, 14:15',
      'en': 'Yesterday, 14:15',
    },
    'notifications_title_saved_sync': {
      'kk': 'Сақтау тізіміңізден жаңалық',
      'ru': 'Обновление списка избранного',
      'en': 'Watchlist Update',
    },
    'notifications_desc_saved_sync': {
      'kk': 'Сақталғандар тізіміндегі анимелер Jikan API-мен синхрондалды.',
      'ru': 'Аниме в списке сохранённых синхронизированы с Jikan API.',
      'en': 'Your saved anime list has been synced with Jikan API.',
    },
    'notifications_tag_community': {
      'kk': 'ҚОҒАМДАСТЫҚ',
      'ru': 'СООБЩЕСТВО',
      'en': 'COMMUNITY',
    },
    'notifications_time_3d': {
      'kk': '3 күн бұрын',
      'ru': '3 дня назад',
      'en': '3 days ago',
    },
    'notifications_title_community': {
      'kk': 'Қоғамдастық және пікірлер',
      'ru': 'Сообщество и отзывы',
      'en': 'Community & Reviews',
    },
    'notifications_desc_community': {
      'kk': 'Сіздің пікіріңізге 42 пайдаланушы лайк басты.',
      'ru': 'Ваш отзыв понравился 42 пользователям.',
      'en': '42 users liked your review.',
    },
    'notifications_tag_update': {
      'kk': 'ЖАҢАРТУ',
      'ru': 'ОБНОВЛЕНИЕ',
      'en': 'UPDATE',
    },
    'notifications_time_5d': {
      'kk': '5 күн бұрын',
      'ru': '5 дней назад',
      'en': '5 days ago',
    },
    'notifications_title_update': {
      'kk': 'Қолданба жаңартуы v2.4',
      'ru': 'Обновление приложения v2.4',
      'en': 'App Update v2.4',
    },
    'notifications_desc_update': {
      'kk': 'Офлайн жүктеу жылдамдығы 2 есе артты.',
      'ru': 'Скорость офлайн-загрузки увеличена в 2 раза.',
      'en': 'Offline download speed is now 2x faster.',
    },
    'notifications_playing_ep_toast': {
      'kk': '«{title}» 13-бөлім қосылуда…',
      'ru': 'Запуск 13-й серии «{title}»…',
      'en': 'Starting "{title}" Episode 13…',
    },
    'notifications_action_watch': {
      'kk': 'Қарау',
      'ru': 'Смотреть',
      'en': 'Watch',
    },
    'notifications_trailer_toast': {
      'kk': 'Трейлер ашылуда…',
      'ru': 'Открытие трейлера…',
      'en': 'Opening trailer…',
    },
    'notifications_action_trailer': {
      'kk': 'Трейлерді тамашалау',
      'ru': 'Смотреть трейлер',
      'en': 'Watch Trailer',
    },
    'notifications_ep_duration': {
      'kk': 'Эпизод ұзақтығы: 24 мин',
      'ru': 'Длительность серии: 24 мин',
      'en': 'Episode duration: 24 min',
    },
    'notifications_badge_ad_free': {
      'kk': 'Жарнамасыз',
      'ru': 'Без рекламы',
      'en': 'Ad-Free',
    },
    'notifications_calendar_toast': {
      'kk': 'Премьера күні күнтізбеге қосылды',
      'ru': 'Дата премьеры добавлена в календарь',
      'en': 'Premiere date added to calendar',
    },
    'notifications_action_calendar': {
      'kk': 'Күнтізбеге қосу',
      'ru': 'В календарь',
      'en': 'Add to Calendar',
    },
    'notifications_comment_quote': {
      'kk': '«Өте керемет финал болды!»',
      'ru': '«Это был потрясающий финал!»',
      'en': '"That was an amazing finale!"',
    },
    'notifications_system_updated': {
      'kk': 'Жүйе жаңартылды',
      'ru': 'Система обновлена',
      'en': 'System updated',
    },
    'notifications_footer_all_shown': {
      'kk': 'Барлық хабарламалар көрсетілді',
      'ru': 'Показаны все уведомления',
      'en': 'All notifications shown',
    },

    // ── Extended Downloads Screen ──
    'downloads_filter_all': {
      'kk': 'Барлығы (14 бөлім)',
      'ru': 'Все (14 серий)',
      'en': 'All (14 episodes)',
    },
    'downloads_filter_seasons': {
      'kk': 'Толық маусымдар (3)',
      'ru': 'Полные сезоны (3)',
      'en': 'Full Seasons (3)',
    },
    'downloads_filter_movies': {
      'kk': 'Фильмдер',
      'ru': 'Фильмы',
      'en': 'Movies',
    },
    'downloads_storage_status_toast': {
      'kk': 'Құрылғы жадының күйі: 45.6 ГБ бос',
      'ru': 'Память устройства: 45.6 ГБ свободно',
      'en': 'Device storage: 45.6 GB free',
    },
    'downloads_free_up_toast': {
      'kk': 'Кэш пен қаралған бөлімдер тазартылды',
      'ru': 'Кэш и просмотренные серии очищены',
      'en': 'Cache and watched episodes cleared',
    },
    'downloads_free_up_btn': {
      'kk': 'Орын босату',
      'ru': 'Освободить место',
      'en': 'Free Up Space',
    },
    'downloads_used_label': {
      'kk': 'Қолданылуда: ',
      'ru': 'Использовано: ',
      'en': 'Used: ',
    },
    'downloads_free_label': {
      'kk': 'Бос орын: ',
      'ru': 'Свободно: ',
      'en': 'Free: ',
    },
    'downloads_legend_other': {
      'kk': 'Басқасы (12.2 ГБ)',
      'ru': 'Другое (12.2 ГБ)',
      'en': 'Other (12.2 GB)',
    },
    'downloads_wifi_only_on': {
      'kk': 'Тек Wi-Fi: Қосулы',
      'ru': 'Только Wi-Fi: Вкл.',
      'en': 'Wi-Fi Only: On',
    },
    'downloads_status_paused': {
      'kk': 'Кідіртілді',
      'ru': 'Пауза',
      'en': 'Paused',
    },
    'downloads_status_downloading': {
      'kk': 'Жүктелуде',
      'ru': 'Загрузка',
      'en': 'Downloading',
    },
    'downloads_stopped_toast': {
      'kk': 'Жүктеу тоқтатылды',
      'ru': 'Загрузка остановлена',
      'en': 'Download stopped',
    },
    'downloads_remaining_time': {
      'kk': '62% • ~1 мин қалды',
      'ru': '62% • ~1 мин осталось',
      'en': '62% • ~1 min left',
    },
    'downloads_titles_count': {
      'kk': '3 тақырып',
      'ru': '3 тайтла',
      'en': '3 titles',
    },
    'downloads_4_ep_info': {
      'kk': '4 бөлім жүктелді (1080p, QazDub)',
      'ru': '4 серии скачано (1080p, QazDub)',
      'en': '4 episodes downloaded (1080p, QazDub)',
    },
    'downloads_watch_offline': {
      'kk': 'Офлайн көру',
      'ru': 'Смотреть офлайн',
      'en': 'Watch Offline',
    },
    'downloads_play_btn': {
      'kk': 'Ойнату',
      'ru': 'Воспроизвести',
      'en': 'Play',
    },
    'downloads_ep_watched_1': {
      'kk': '24 мин • 610 МБ • Толық қаралды',
      'ru': '24 мин • 610 МБ • Просмотрено',
      'en': '24 min • 610 MB • Watched',
    },
    'downloads_ep_watched_2': {
      'kk': '24 мин • 595 МБ • Толық қаралды',
      'ru': '24 мин • 595 МБ • Просмотрено',
      'en': '24 min • 595 MB • Watched',
    },
    'downloads_ep_watching_3': {
      'kk': '24 мин • 620 МБ • Қаралуда (14:28)',
      'ru': '24 мин • 620 МБ • Просмотр (14:28)',
      'en': '24 min • 620 MB • Watching (14:28)',
    },
    'downloads_ep_new_4': {
      'kk': '25 мин • 640 МБ • Жаңа',
      'ru': '25 мин • 640 МБ • Новое',
      'en': '25 min • 640 MB • New',
    },
    'downloads_removed_item_toast': {
      'kk': '«{title}» жүктеулерден өшірілді',
      'ru': '«{title}» удалено из загрузок',
      'en': '"{title}" removed from downloads',
    },
    'downloads_settings_title': {
      'kk': 'Жүктеу баптаулары',
      'ru': 'Настройки загрузок',
      'en': 'Download Settings',
    },
    'downloads_auto_next_title': {
      'kk': 'Келесі бөлімді авто-жүктеу',
      'ru': 'Автозагрузка следующей серии',
      'en': 'Auto-download Next Episode',
    },
    'downloads_auto_next_desc': {
      'kk': 'Көрген соң ескі бөлім өшіріліп, келесісі автоматты жазылады',
      'ru': 'После просмотра старая серия удаляется и скачивается следующая',
      'en': 'Deletes watched episode and automatically downloads the next one',
    },
    'downloads_quality_title': {
      'kk': 'Жүктеу сапасы',
      'ru': 'Качество загрузки',
      'en': 'Download Quality',
    },
    'downloads_quality_value': {
      'kk': '1080p Full HD (ұсынылады)',
      'ru': '1080p Full HD (рекомендуется)',
      'en': '1080p Full HD (recommended)',
    },
    'downloads_quality_toast': {
      'kk': 'Жүктеу сапасы: 1080p Full HD',
      'ru': 'Качество загрузки: 1080p Full HD',
      'en': 'Download quality: 1080p Full HD',
    },
    'downloads_change_btn': {
      'kk': 'Өзгерту',
      'ru': 'Изменить',
      'en': 'Change',
    },

    // ── Welcome / Login / Onboarding Extended ──
    'welcome_hero_title': {
      'kk': 'Arigato Play-ге қош\nкелдіңіз!',
      'ru': 'Добро пожаловать в\nArigato Play!',
      'en': 'Welcome to\nArigato Play!',
    },
    'welcome_hero_subtitle': {
      'kk': 'Қазақ тіліндегі премиум аниме дубляжы және 4K сападағы таңдаулы туындылар әлемі',
      'ru': 'Мир премиум аниме-дубляжа и избранных тайтлов в качестве 4K',
      'en': 'World of premium anime dubbing and curated titles in 4K quality',
    },
    'welcome_tag_1000_anime': {
      'kk': '1000+ Аниме',
      'ru': '1000+ Аниме',
      'en': '1000+ Anime',
    },
    'welcome_tag_qazdub': {
      'kk': 'QazDub дубляжы',
      'ru': 'Озвучка QazDub',
      'en': 'QazDub Audio',
    },
    'welcome_have_account_login': {
      'kk': 'Менде тіркелгі бар (Кіру)',
      'ru': 'У меня есть аккаунт (Войти)',
      'en': 'I have an account (Sign In)',
    },
    'welcome_terms_toast': {
      'kk': 'Пайдалану ережелері парақшасы',
      'ru': 'Страница правил пользования',
      'en': 'Terms of Use page',
    },
    'welcome_privacy_toast': {
      'kk': 'Құпиялылық саясаты парақшасы',
      'ru': 'Страница политики конфиденциальности',
      'en': 'Privacy Policy page',
    },
    'welcome_footer_prefix': {
      'kk': 'Жалғастыру арқылы сіз ',
      'ru': 'Продолжая, вы принимаете ',
      'en': 'By continuing, you accept the ',
    },
    'welcome_footer_terms': {
      'kk': 'пайдалану ережелері',
      'ru': 'правила пользования',
      'en': 'Terms of Use',
    },
    'welcome_footer_and': {
      'kk': ' мен\n',
      'ru': ' и\n',
      'en': ' and\n',
    },
    'welcome_footer_privacy': {
      'kk': 'құпиялылық саясатын',
      'ru': 'политику конфиденциальности',
      'en': 'Privacy Policy',
    },
    'welcome_footer_suffix': {
      'kk': ' қабылдайсыз.',
      'ru': '.',
      'en': '.',
    },
    'login_social_toast': {
      'kk': '{provider} арқылы кіру орындалуда...',
      'ru': 'Вход через {provider}...',
      'en': 'Signing in with {provider}...',
    },
    'login_forgot_toast': {
      'kk': 'Құпия сөзді қалпына келтіру сілтемесі поштаңызға жіберіледі.',
      'ru': 'Ссылка для сброса пароля отправлена на вашу почту.',
      'en': 'Password reset link has been sent to your email.',
    },
    'login_success_toast': {
      'kk': 'Қайта оралуыңызбен! Жеке кабинетіңізге сәтті кірдіңіз.',
      'ru': 'С возвращением! Вы успешно вошли в аккаунт.',
      'en': 'Welcome back! You have signed in.',
    },
    'login_hero_subtitle': {
      'kk': 'Сүйікті анимелеріңіз бен таңдаулы\nтоптамаңызды көруді жалғастырыңыз',
      'ru': 'Продолжайте смотреть любимые аниме\nи избранные коллекции',
      'en': 'Continue watching your favorite anime\nand curated collections',
    },
    'login_google_btn': {
      'kk': 'Google арқылы кіру',
      'ru': 'Войти через Google',
      'en': 'Sign in with Google',
    },
    'login_apple_btn': {
      'kk': 'Apple арқылы кіру',
      'ru': 'Войти через Apple',
      'en': 'Sign in with Apple',
    },
    'login_or_email': {
      'kk': 'НЕМЕСЕ E-MAIL АРҚЫЛЫ',
      'ru': 'ИЛИ ЧЕРЕЗ E-MAIL',
      'en': 'OR WITH E-MAIL',
    },
    'login_password_hint': {
      'kk': 'Құпия сөзді енгізіңіз',
      'ru': 'Введите пароль',
      'en': 'Enter password',
    },
    'login_remember_me': {
      'kk': 'Мені есте сақтау',
      'ru': 'Запомнить меня',
      'en': 'Remember me',
    },
    'login_no_account_prompt': {
      'kk': 'Аккаунтыңыз жоқ па? ',
      'ru': 'Нет аккаунта? ',
      'en': 'Don\'t have an account? ',
    },
    'login_register_link': {
      'kk': 'Тіркелу',
      'ru': 'Регистрация',
      'en': 'Sign Up',
    },
    'onboarding_step_1_3': {
      'kk': 'Қадам 1 / 3',
      'ru': 'Шаг 1 / 3',
      'en': 'Step 1 / 3',
    },
    'onboarding_step_2_3': {
      'kk': 'Қадам 2 / 3',
      'ru': 'Шаг 2 / 3',
      'en': 'Step 2 / 3',
    },
    'onboarding_step_3_3': {
      'kk': 'Қадам 3 / 3',
      'ru': 'Шаг 3 / 3',
      'en': 'Step 3 / 3',
    },
    'onboarding_personal_recs': {
      'kk': 'ЖЕКЕ ҰСЫНЫСТАР',
      'ru': 'ЛИЧНЫЕ РЕКОМЕНДАЦИИ',
      'en': 'PERSONALIZED PICKS',
    },
    'onboarding_emotion_title': {
      'kk': 'Сізге қандай эмоция қажет?',
      'ru': 'Какие эмоции вы ищете?',
      'en': 'What vibe are you looking for?',
    },
    'onboarding_emotion_subtitle': {
      'kk': 'Қызығушылықтарыңызды белгілеңіз (кемінде 3-еуі):',
      'ru': 'Выберите ваши интересы (минимум 3):',
      'en': 'Select your interests (at least 3):',
    },
    'onboarding_cat_adrenaline': {
      'kk': 'АДРЕНАЛИН МЕН ШАЙҚАС',
      'ru': 'АДРЕНАЛИН И БИТВЫ',
      'en': 'ADRENALINE & BATTLES',
    },
    'onboarding_cat_adrenaline_sub': {
      'kk': 'Шонен & Шайқас',
      'ru': 'Сёнэн и Бои',
      'en': 'Shonen & Action',
    },
    'onboarding_cat_magic': {
      'kk': 'СИҚЫР МЕН ҚИЯЛ',
      'ru': 'МАГИЯ И ФАНТАЗИЯ',
      'en': 'MAGIC & IMAGINATION',
    },
    'onboarding_cat_magic_sub': {
      'kk': 'Мистика & Әлемдер',
      'ru': 'Мистика и Миры',
      'en': 'Mysticism & Worlds',
    },
    'onboarding_cat_emotion': {
      'kk': 'СЕЗІМ МЕН ТЕРЕҢДІК',
      'ru': 'ЧУВСТВА И ГЛУБИНА',
      'en': 'FEELINGS & DEPTH',
    },
    'onboarding_cat_emotion_sub': {
      'kk': 'Драма & Көңіл-күй',
      'ru': 'Драма и Настроение',
      'en': 'Drama & Mood',
    },
    'onboarding_chip_action_shonen': {
      'kk': 'Экшн & Шонен',
      'ru': 'Экшен и Сёнэн',
      'en': 'Action & Shonen',
    },
    'onboarding_chip_samurai': {
      'kk': 'Самурайлар',
      'ru': 'Самураи',
      'en': 'Samurai',
    },
    'onboarding_chip_superheroes': {
      'kk': 'Суперқаһармандар',
      'ru': 'Супергерои',
      'en': 'Superheroes',
    },
    'onboarding_chip_sports': {
      'kk': 'Спорт & Жарыс',
      'ru': 'Спорт и Соревнования',
      'en': 'Sports & Competition',
    },
    'onboarding_chip_fantasy': {
      'kk': 'Фэнтези',
      'ru': 'Фэнтези',
      'en': 'Fantasy',
    },
    'onboarding_chip_isekai': {
      'kk': 'Исекай (Өзге әлем)',
      'ru': 'Исекай (Другой мир)',
      'en': 'Isekai (Another World)',
    },
    'onboarding_chip_mythology': {
      'kk': 'Мифология',
      'ru': 'Мифология',
      'en': 'Mythology',
    },
    'onboarding_chip_time_travel': {
      'kk': 'Уақыт саяхаты',
      'ru': 'Путешествия во времени',
      'en': 'Time Travel',
    },
    'onboarding_chip_romance': {
      'kk': 'Романтика',
      'ru': 'Романтика',
      'en': 'Romance',
    },
    'onboarding_chip_psych_thriller': {
      'kk': 'Психологиялық триллер',
      'ru': 'Психологический триллер',
      'en': 'Psychological Thriller',
    },
    'onboarding_chip_detective': {
      'kk': 'Детектив',
      'ru': 'Детектив',
      'en': 'Mystery',
    },
    'onboarding_chip_comedy_slice': {
      'kk': 'Комедия & Күнделікті',
      'ru': 'Комедия и Повседневность',
      'en': 'Comedy & Slice of Life',
    },
    'onboarding_curated_set': {
      'kk': 'ТАҢДАУЛЫ ЖИНАҚ',
      'ru': 'ИЗБРАННАЯ ПОДБОРКА',
      'en': 'CURATED COLLECTION',
    },
    'onboarding_match_pct': {
      'kk': '{pct}% сәйкестік',
      'ru': '{pct}% совпадение',
      'en': '{pct}% match',
    },
    'onboarding_match_desc': {
      'kk': 'Таңдауыңыз бойынша {count} танымал туынды сәйкес келеді!',
      'ru': 'По вашему выбору подходит {count} популярных тайтлов!',
      'en': '{count} popular titles match your selection!',
    },
    'onboarding_min_genres_ready': {
      'kk': 'Кемінде 3 жанр қажет ({count}/3 дайын)',
      'ru': 'Минимум 3 жанра ({count}/3 готово)',
      'en': 'At least 3 genres ({count}/3 ready)',
    },
    'onboarding_min_genres_needed': {
      'kk': 'Кемінде 3 жанр қажет ({count}/3)',
      'ru': 'Минимум 3 жанра ({count}/3)',
      'en': 'At least 3 genres ({count}/3)',
    },
    'onboarding_selected_count': {
      'kk': '{count} белгіленді',
      'ru': 'Выбрано: {count}',
      'en': '{count} selected',
    },
    'onboarding_anime_added_toast': {
      'kk': '{count} аниме жеке лентаңызға сәтті қосылды!',
      'ru': '{count} аниме добавлено в вашу ленту!',
      'en': '{count} anime added to your personal feed!',
    },
    'onboarding_matching_badge': {
      'kk': 'Сәйкестендіру',
      'ru': 'Подбор',
      'en': 'Matching',
    },
    'onboarding_anime_title': {
      'kk': 'Сізге қандай анимелер\nұнайды?',
      'ru': 'Какие аниме вам\nнравятся?',
      'en': 'Which anime do you\nlike?',
    },
    'onboarding_anime_subtitle': {
      'kk': 'Кемінде 3 туындыны белгілеңіз. Таңдауыңыз бойынша жеке лентаңыз бен ұсыныстар жүйесін құрамыз.',
      'ru': 'Выберите минимум 3 тайтла. На основе вашего выбора мы создадим персональную ленту.',
      'en': 'Select at least 3 titles. We will build your personalized feed based on your picks.',
    },
    'onboarding_skip': {
      'kk': 'Өткізу',
      'ru': 'Пропустить',
      'en': 'Skip',
    },
    'onboarding_analysis_title': {
      'kk': 'ТАҢДАУ БОЙЫНША ТАЛДАУ',
      'ru': 'АНАЛИЗ ПРЕДПОЧТЕНИЙ',
      'en': 'PREFERENCE ANALYSIS',
    },
    'onboarding_analysis_desc': {
      'kk': 'Алғашқы 30 серия жеке бейімделеді',
      'ru': 'Первые 30 тайтлов подбираются индивидуально',
      'en': 'First 30 titles tailored to you',
    },
    'onboarding_min_anime_ready': {
      'kk': 'Кемінде 3 аниме қажет ({count}/3 дайын)',
      'ru': 'Минимум 3 аниме ({count}/3 готово)',
      'en': 'At least 3 anime ({count}/3 ready)',
    },
    'onboarding_min_anime_needed': {
      'kk': 'Кемінде 3 аниме қажет ({count}/3)',
      'ru': 'Минимум 3 аниме ({count}/3)',
      'en': 'At least 3 anime ({count}/3)',
    },
    'register_social_toast': {
      'kk': '{provider} арқылы тіркелу таңдалды...',
      'ru': 'Регистрация через {provider}...',
      'en': 'Signing up with {provider}...',
    },
    'register_terms_required_toast': {
      'kk': 'Жалғастыру үшін қолдану шарттарымен келісу қажет',
      'ru': 'Для продолжения необходимо принять условия использования',
      'en': 'Please agree to the Terms of Use to continue',
    },
    'register_welcome_toast': {
      'kk': 'Қош келдіңіз! Жеке лентаңыз сәтті құрылды.',
      'ru': 'Добро пожаловать! Ваша персональная лента создана.',
      'en': 'Welcome! Your personal feed is ready.',
    },
    'register_hero_title': {
      'kk': 'Аккаунт құрып, көруді\nбастаңыз',
      'ru': 'Создайте аккаунт и\nначните просмотр',
      'en': 'Create an account &\nstart watching',
    },
    'register_hero_subtitle': {
      'kk': 'Таңдалған анимелер мен жанрларыңыз жеке профиліңізде сақталады.',
      'ru': 'Выбранные аниме и жанры сохранятся в вашем профиле.',
      'en': 'Your selected anime and genres will be saved to your profile.',
    },
    'register_summary_ready': {
      'kk': 'Таңдалған топтама дайын',
      'ru': 'Подборка готова',
      'en': 'Selection Ready',
    },
    'register_summary_counts': {
      'kk': '{genres} жанр таңдалды',
      'ru': 'Выбрано жанров: {genres}',
      'en': '{genres} genres selected',
    },
    'register_confirm_password_label': {
      'kk': 'Құпиясөзді қайта теру',
      'ru': 'Повторите пароль',
      'en': 'Confirm Password',
    },
    'register_confirm_password_hint': {
      'kk': 'Құпиясөзді қайта енгізіңіз',
      'ru': 'Введите пароль еще раз',
      'en': 'Re-enter your password',
    },
    'register_badge_match': {
      'kk': 'Дәл сәйкес болуы тиіс',
      'ru': 'Должны совпадать',
      'en': 'Must match',
    },
    'register_passwords_mismatch': {
      'kk': 'Құпиясөздер сәйкес келмейді! Қайта тексеріңіз.',
      'ru': 'Пароли не совпадают! Проверьте ввод.',
      'en': 'Passwords do not match! Please check again.',
    },
    'register_email_invalid': {
      'kk': 'Дұрыс e-mail мекенжайын енгізіңіз.',
      'ru': 'Введите корректный e-mail адрес.',
      'en': 'Please enter a valid e-mail address.',
    },
    'register_password_short': {
      'kk': 'Құпиясөз кемінде 6 таңбадан тұруы тиіс.',
      'ru': 'Пароль должен содержать минимум 6 символов.',
      'en': 'Password must be at least 6 characters.',
    },
    'register_google_btn': {
      'kk': 'Google арқылы тіркелу',
      'ru': 'Регистрация через Google',
      'en': 'Sign up with Google',
    },
    'register_apple_btn': {
      'kk': 'Apple арқылы тіркелу',
      'ru': 'Регистрация через Apple',
      'en': 'Sign up with Apple',
    },
    'register_username_label': {
      'kk': 'Аты-жөні немесе лақап аты',
      'ru': 'Имя или никнейм',
      'en': 'Name or Username',
    },
    'register_badge_required': {
      'kk': 'Міндетті',
      'ru': 'Обязательно',
      'en': 'Required',
    },
    'register_username_hint': {
      'kk': 'Мысалы: Tanjiro_KZ',
      'ru': 'Например: Tanjiro_KZ',
      'en': 'e.g. Tanjiro_KZ',
    },
    'register_badge_verify': {
      'kk': 'Растау қажет',
      'ru': 'Требуется подтверждение',
      'en': 'Verification required',
    },
    'register_badge_min_chars': {
      'kk': 'Кемінде 8 таңба',
      'ru': 'Минимум 8 символов',
      'en': 'At least 8 characters',
    },
    'register_terms_1': {
      'kk': 'Қолдану шарттары ',
      'ru': 'Принимаю ',
      'en': 'I agree to the ',
    },
    'register_terms_2': {
      'kk': 'мен ',
      'ru': 'условия использования и ',
      'en': 'Terms of Use and ',
    },
    'register_terms_3': {
      'kk': 'құпиялылық саясатымен ',
      'ru': 'политику конфиденциальности',
      'en': 'Privacy Policy',
    },
    'register_terms_4': {
      'kk': 'келісемін',
      'ru': '',
      'en': '',
    },
    'register_submit_btn': {
      'kk': 'Тіркелу және бастау',
      'ru': 'Зарегистрироваться и начать',
      'en': 'Sign Up & Start',
    },
    'register_have_account_prompt': {
      'kk': 'Тіркелгенсіз бе? ',
      'ru': 'Уже есть аккаунт? ',
      'en': 'Already have an account? ',
    },
    'episode_watched': {
      'kk': 'Қаралды',
      'ru': 'Просмотрено',
      'en': 'Watched',
    },
    'watch_history_remove_tooltip': {
      'kk': 'Тарихтан өшіру',
      'ru': 'Удалить из истории',
      'en': 'Remove from history',
    },
    'watch_history_clear_btn': {
      'kk': 'Тарихты тазалау',
      'ru': 'Очистить историю',
      'en': 'Clear history',
    },
    'continue_remaining_min': {
      'kk': '{min} мин қалды',
      'ru': 'Осталось {min} мин',
      'en': '{min} min left',
    },
  };

  /// Жанрлардың API мәндерін (Action, Sci-Fi, т.б.) 3 тілде көрсету картасы.
  /// API сұраныстары әрқашан ағылшынша мәнді қолданады.
  static const Map<String, Map<String, String>> _genreTranslations = {
    'Action': {
      'kk': 'Экшен',
      'ru': 'Экшен',
      'en': 'Action',
    },
    'Romance': {
      'kk': 'Романтика',
      'ru': 'Романтика',
      'en': 'Romance',
    },
    'Fantasy': {
      'kk': 'Фэнтези',
      'ru': 'Фэнтези',
      'en': 'Fantasy',
    },
    'Sci-Fi': {
      'kk': 'Ғылыми фантастика',
      'ru': 'Фантастика',
      'en': 'Sci-Fi',
    },
    'Adventure': {
      'kk': 'Шытырман оқиға',
      'ru': 'Приключения',
      'en': 'Adventure',
    },
    'Comedy': {
      'kk': 'Комедия',
      'ru': 'Комедия',
      'en': 'Comedy',
    },
    'Drama': {
      'kk': 'Драма',
      'ru': 'Драма',
      'en': 'Drama',
    },
    'Horror': {
      'kk': 'Қорқынышты',
      'ru': 'Ужасы',
      'en': 'Horror',
    },
    'Sports': {
      'kk': 'Спорт',
      'ru': 'Спорт',
      'en': 'Sports',
    },
    'Mystery': {
      'kk': 'Детектив',
      'ru': 'Детектив',
      'en': 'Mystery',
    },
    'Supernatural': {
      'kk': 'Тыلسым күштер',
      'ru': 'Сверхъестественное',
      'en': 'Supernatural',
    },
    'Slice of Life': {
      'kk': 'Күнделікті өмір',
      'ru': 'Повседневность',
      'en': 'Slice of Life',
    },
    'Thriller': {
      'kk': 'Триллер',
      'ru': 'Триллер',
      'en': 'Thriller',
    },
    'Psychological': {
      'kk': 'Психологиялық',
      'ru': 'Психология',
      'en': 'Psychological',
    },
    'Mecha': {
      'kk': 'Меха',
      'ru': 'Меха',
      'en': 'Mecha',
    },
    'Music': {
      'kk': 'Музыка',
      'ru': 'Музыка',
      'en': 'Music',
    },
    'Mahou Shoujo': {
      'kk': 'Сиқырлы қыздар',
      'ru': 'Махо-сёдзё',
      'en': 'Mahou Shoujo',
    },
    'Ecchi': {
      'kk': 'Этти',
      'ru': 'Этти',
      'en': 'Ecchi',
    },
  };

  /// Негізгі аударма функциясы.
  /// Fallback тәртібі: currentLanguage -> en -> key.
  /// Жоқ кілттер тек debug режимінде логқа жазылады.
  static String t(String key, [String? langOverride]) {
    final String lang = langOverride ?? localeNotifier.currentLanguage;
    final Map<String, String>? entry = translations[key];
    if (entry == null) {
      if (kDebugMode) {
        debugPrint('[LOCALE] Missing translation key: "$key" (lang=$lang)');
      }
      return key;
    }
    final String? localized = entry[lang];
    if (localized != null && localized.isNotEmpty) {
      return localized;
    }
    if (kDebugMode) {
      debugPrint(
        '[LOCALE] Missing "$lang" translation for key: "$key", falling back to "en"',
      );
    }
    return entry['en'] ?? key;
  }

  /// Параметрлері бар аударма (мысалы: {title}, {num}, {lang}).
  static String tp(
    String key,
    Map<String, String> params, [
    String? langOverride,
  ]) {
    String result = t(key, langOverride);
    params.forEach((placeholder, value) {
      result = result.replaceAll('{$placeholder}', value);
    });
    return result;
  }

  /// Экземпляр арқылы шақыру (backward compatibility).
  String translate(String key) => t(key, locale.languageCode);

  /// Жанрдың API мәнін (мысалы 'Action') ағымдағы тілдегі атауға аудару.
  static String displayGenre(String apiGenre, [String? langOverride]) {
    final String trimmed = apiGenre.trim();
    if (trimmed.isEmpty) return t('anime_default_genre', langOverride);
    final String lang = langOverride ?? localeNotifier.currentLanguage;

    final Map<String, String>? direct = _genreTranslations[trimmed];
    if (direct != null) {
      return direct[lang] ?? direct['en'] ?? trimmed;
    }
    // Case-insensitive немесе бұрын сақталған қазақша/орысша жанр атауын табу
    for (final entry in _genreTranslations.entries) {
      if (entry.key.toLowerCase() == trimmed.toLowerCase() ||
          entry.value['kk'] == trimmed ||
          entry.value['ru'] == trimmed) {
        return entry.value[lang] ?? entry.value['en'] ?? entry.key;
      }
    }
    return trimmed;
  }

  /// Аниме форматын (TV, MOVIE, OVA, ONA, SPECIAL) 3 тілде көрсету.
  static String displayFormat(
    String? apiFormat, {
    bool fullMovieLabel = false,
    String? langOverride,
  }) {
    final String f = (apiFormat ?? 'TV').toUpperCase().trim();
    switch (f) {
      case 'MOVIE':
        return t(
          fullMovieLabel ? 'format_movie_full' : 'format_movie',
          langOverride,
        );
      case 'OVA':
        return t('format_ova', langOverride);
      case 'ONA':
        return t('format_ona', langOverride);
      case 'SPECIAL':
        return t('format_special', langOverride);
      case 'TV_SHORT':
        return t('format_tv_short', langOverride);
      case 'MUSIC':
        return t('format_music', langOverride);
      case 'TV':
      default:
        return t('format_tv', langOverride);
    }
  }

  /// Аниме мәртебесін (RELEASING, FINISHED, NOT_YET_RELEASED, CANCELLED, HIATUS) 3 тілде көрсету.
  static String displayStatus(String? apiStatus, [String? langOverride]) {
    final String s = (apiStatus ?? '').toUpperCase().trim();
    switch (s) {
      case 'RELEASING':
        return t('status_releasing', langOverride);
      case 'FINISHED':
        return t('status_finished', langOverride);
      case 'NOT_YET_RELEASED':
        return t('status_not_yet_released', langOverride);
      case 'CANCELLED':
        return t('status_cancelled', langOverride);
      case 'HIATUS':
        return t('status_hiatus', langOverride);
      default:
        return t('status_finished', langOverride);
    }
  }

  /// Серия санын тілдің көптік (plural) ережесіне сай пішімдеу:
  /// - kk: "12 серия"
  /// - ru: "1 серия", "2 серии", "5 серий", "12 серий", "21 серия"
  /// - en: "1 episode", "12 episodes"
  static String formatEpisodes(int count, [String? langOverride]) {
    final String lang = langOverride ?? localeNotifier.currentLanguage;
    final int n = count.abs();
    if (lang == 'en') {
      return n == 1 ? '$count episode' : '$count episodes';
    }
    if (lang == 'ru') {
      final int mod10 = n % 10;
      final int mod100 = n % 100;
      if (mod10 == 1 && mod100 != 11) {
        return '$count серия';
      }
      if (mod10 >= 2 && mod10 <= 4 && (mod100 < 10 || mod100 >= 20)) {
        return '$count серии';
      }
      return '$count серий';
    }
    return '$count серия';
  }

  /// Ұзақтықты пішімдеу (мысалы: "24 мин" / "24 min").
  static String formatDuration(int? minutes, [String? langOverride]) {
    final int mins = (minutes != null && minutes > 0) ? minutes : 24;
    return '$mins ${t('unit_min', langOverride)}';
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return LocaleNotifier.supportedCodes.contains(locale.languageCode);
  }

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(AppLocalizations(locale));
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

/// Ескі API-мен кері үйлесімділік (AppLanguageController -> localeNotifier).
class AppLanguageController {
  static String get currentLangCode => localeNotifier.currentLanguage;
  static String get currentLanguageCode => localeNotifier.currentLanguage;

  static Future<void> changeLanguage(String langCode) async {
    await localeNotifier.setLanguage(langCode);
  }
}

/// Ыңғайлы синтаксис: `context.tr('nav_home')` және `'nav_home'.tr()`
extension LocalizationExtension on BuildContext {
  String tr(String key) => AppLocalizations.t(key);
}

extension StringTranslationExtension on String {
  String tr() => AppLocalizations.t(this);
}
