import 'package:atta/src/performance/feed_performance.dart';
import 'dart:async';

import 'package:atta/src/services/listings_service.dart';
import 'package:atta/src/services/recent_searches_service.dart';
import 'package:atta/src/widgets/web_search_hint.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class HomeSearchChoice {
  const HomeSearchChoice(this.query, this.category);

  final String query;
  final String category;
}

class HomeSearchSuggestionsScreen extends StatefulWidget {
  const HomeSearchSuggestionsScreen({
    super.key,
    required this.listings,
    required this.recentSearches,
    this.initialQuery = '',
    this.onDesktopChoice,
    this.onDesktopFilters,
    this.onFilters,
  });

  final ListingsService listings;
  final RecentSearchesService recentSearches;
  final String initialQuery;
  final ValueChanged<HomeSearchChoice>? onDesktopChoice;
  final VoidCallback? onDesktopFilters;
  final ValueChanged<String>? onFilters;

  @override
  State<HomeSearchSuggestionsScreen> createState() =>
      _HomeSearchSuggestionsScreenState();
}

class _HomeSearchSuggestionsScreenState
    extends State<HomeSearchSuggestionsScreen> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialQuery);
  final FocusNode _focusNode = FocusNode();
  final _suggestions = OverlayPortalController();
  final _searchAnchor = LayerLink();
  Timer? _debounce;
  int _requestSerial = 0;
  bool _loading = false;
  bool _failed = false;
  List<HomeSearchChoice> _choices = const [];
  List<RecentSearch> _recent = const [];

  @override
  void initState() {
    super.initState();
    _loadRecent();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.onDesktopChoice == null) _focusNode.requestFocus();
    });
    if (widget.initialQuery.trim().isNotEmpty) {
      _schedule(widget.initialQuery);
    }
  }

  Future<void> _loadRecent() async {
    final recent = await widget.recentSearches.load();
    if (mounted) setState(() => _recent = recent);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _requestSerial++;
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _schedule(String raw) {
    _debounce?.cancel();
    final request = ++_requestSerial;
    final query = raw.trim();
    setState(() {
      _choices = const [];
      _loading = query.isNotEmpty;
      _failed = false;
    });
    if (query.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        var choices = await _loadChoices(query);
        if (!mounted || request != _requestSerial) return;
        final correctedLayout = _otherKeyboardLayout(query);
        if (choices.isEmpty && correctedLayout != null) {
          choices = await _loadChoices(correctedLayout);
          if (!mounted || request != _requestSerial) return;
        }
        setState(() {
          _choices = choices;
          _loading = false;
        });
      } catch (_) {
        if (!mounted || request != _requestSerial) return;
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    });
  }

  Future<List<HomeSearchChoice>> _loadChoices(String query) async {
    final page = await widget.listings.getListingsPage(
      category: 'Все',
      search: query,
      limit: 50,
    );
    final queryWords = _searchWords(query);
    final ranked = <({HomeSearchChoice choice, int score, int order})>[];
    final seen = <String>{};

    void add(String label, String category) {
      final text = label.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (text.isEmpty || category.isEmpty) return;
      final words = _searchWords(text);
      final key = '${words.join(' ')}|$category';
      if (!seen.add(key)) return;
      final score = _suggestionScore(queryWords, words);
      if (score == null) return;
      ranked.add((
        choice: HomeSearchChoice(text, category),
        score: score,
        order: ranked.length,
      ));
    }

    for (final item in page.items) {
      final car = item.car;
      if (item.category == 'Авто' && car != null) {
        final brand = car.brand.trim();
        final model = car.model.trim();
        final generation = car.generation.trim();
        add(brand, item.category);
        if (brand.isNotEmpty && model.isNotEmpty) {
          add('$brand $model', item.category);
          if (generation.isNotEmpty) {
            add('$brand $model $generation', item.category);
          }
        }
      }
      add(item.oemPartNumber ?? '', item.category);
      add(item.title, item.category);
    }
    ranked.sort((a, b) {
      final byScore = a.score.compareTo(b.score);
      return byScore == 0 ? a.order.compareTo(b.order) : byScore;
    });
    return ranked.take(5).map((item) => item.choice).toList(growable: false);
  }

  void _choose(HomeSearchChoice choice) {
    final onDesktopChoice = widget.onDesktopChoice;
    if (onDesktopChoice == null) {
      Navigator.of(context).pop(choice);
      return;
    }
    _suggestions.hide();
    _focusNode.unfocus();
    _controller.text = choice.query;
    _schedule(choice.query);
    onDesktopChoice(choice);
  }

  IconData _iconFor(String category) {
    switch (category) {
      case 'Авто':
        return Icons.directions_car_outlined;
      case 'Запчасти':
        return Icons.build_outlined;
      case 'Животные':
        return Icons.pets_outlined;
      case 'Недвижимость':
        return Icons.home_outlined;
      case 'Электроника':
        return Icons.devices_outlined;
      case 'Одежда':
        return Icons.checkroom_outlined;
      default:
        return Icons.category_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    performance.screen(context, FeedPage.search);
    final query = _controller.text.trim();
    final colors = Theme.of(context).colorScheme;
    final desktop = widget.onDesktopChoice != null;
    final field = TextField(
      key: const ValueKey('home_suggestions_field'),
      controller: _controller,
      focusNode: _focusNode,
      textInputAction: TextInputAction.search,
      onTap: desktop ? _suggestions.show : null,
      onChanged: (value) {
        if (desktop) _suggestions.show();
        _schedule(value);
      },
      onSubmitted: (value) {
        final text = value.trim();
        if (text.isNotEmpty) _choose(HomeSearchChoice(text, 'Все'));
      },
      decoration: InputDecoration(
        hintText: desktop && kIsWeb ? null : 'Что ищете?',
        hint: desktop && kIsWeb
            ? WebSearchHint(controller: _controller, focusNode: _focusNode)
            : null,
        prefixIcon: const Icon(Icons.search),
        suffixIcon: query.isEmpty && widget.onDesktopFilters == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (query.isNotEmpty)
                    IconButton(
                      tooltip: 'Очистить',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _controller.clear();
                        _schedule('');
                        _focusNode.requestFocus();
                      },
                    ),
                  if (widget.onDesktopFilters case final openFilters?)
                    IconButton(
                      tooltip: 'Фильтры',
                      icon: const Icon(Icons.tune),
                      onPressed: () {
                        _suggestions.hide();
                        _focusNode.unfocus();
                        openFilters();
                      },
                    ),
                ],
              ),
        filled: true,
        fillColor: !desktop && colors.brightness == Brightness.dark
            ? Color.alphaBlend(
                colors.onSurface.withValues(alpha: 0.12),
                colors.surface,
              )
            : null,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        isDense: true,
      ),
    );
    final results = query.isEmpty
        ? _recent.isEmpty
            ? const Center(
                child: Text('Начните вводить название или номер запчасти'))
            : ListView(
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
                    child: Text('Недавние поиски'),
                  ),
                  for (final item in _recent)
                    ListTile(
                      leading: const Icon(Icons.history),
                      title: Text(item.query,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle:
                          item.category == 'Все' ? null : Text(item.category),
                      onTap: () =>
                          _choose(HomeSearchChoice(item.query, item.category)),
                    ),
                ],
              )
        : _loading
            ? const Center(child: CircularProgressIndicator())
            : _failed
                ? Center(
                    child: TextButton(
                      onPressed: () => _schedule(query),
                      child: const Text(
                          'Не удалось загрузить подсказки. Повторить'),
                    ),
                  )
                : ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      for (final choice in _choices)
                        ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 16),
                          leading: Icon(_iconFor(choice.category)),
                          title: Text(choice.query,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15)),
                          subtitle: Text(choice.category,
                              style: const TextStyle(fontSize: 12)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _choose(choice),
                        ),
                      if (_choices.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Подсказок нет. Попробуйте уточнить запрос.',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ),
                      ListTile(
                        leading: const Icon(Icons.search),
                        title: const Text('Искать по запросу'),
                        onTap: () => _choose(HomeSearchChoice(query, 'Все')),
                      ),
                    ],
                  );
    if (!desktop) {
      return Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: () => Navigator.of(context).pop()),
          titleSpacing: 0,
          title: field,
          actions: [
            if (widget.onFilters case final openFilters?)
              IconButton.filledTonal(
                tooltip: 'Фильтры',
                icon: const Icon(Icons.tune_rounded),
                onPressed: () {
                  _focusNode.unfocus();
                  openFilters(_controller.text.trim());
                },
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: results,
      );
    }
    return LayoutBuilder(builder: (context, constraints) {
      return TapRegion(
        groupId: _searchAnchor,
        onTapOutside: (_) {
          _suggestions.hide();
          _focusNode.unfocus();
        },
        child: OverlayPortal(
          controller: _suggestions,
          overlayChildBuilder: (context) => Positioned(
            width: constraints.maxWidth,
            child: CompositedTransformFollower(
              link: _searchAnchor,
              showWhenUnlinked: false,
              targetAnchor: Alignment.bottomLeft,
              offset: const Offset(0, 6),
              child: TapRegion(
                groupId: _searchAnchor,
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    height: (MediaQuery.sizeOf(context).height * 0.45)
                        .clamp(120, 360)
                        .toDouble(),
                    child: results,
                  ),
                ),
              ),
            ),
          ),
          child: CompositedTransformTarget(
            link: _searchAnchor,
            child: Row(
              children: [
                Expanded(child: field),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: query.isEmpty
                      ? null
                      : () => _choose(HomeSearchChoice(query, 'Все')),
                  child: const Text('Найти'),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

const _cyrillic = 'абвгдеёжзийклмнопрстуфхцчшщъыьэюя';
const _latin = [
  'a',
  'b',
  'v',
  'g',
  'd',
  'e',
  'e',
  'zh',
  'z',
  'i',
  'y',
  'k',
  'l',
  'm',
  'n',
  'o',
  'p',
  'r',
  's',
  't',
  'u',
  'f',
  'h',
  'ts',
  'ch',
  'sh',
  'sch',
  '',
  'y',
  '',
  'e',
  'yu',
  'ya',
];

final _wordSeparator = RegExp(r'[^a-zа-яё0-9]+');
final _digit = RegExp(r'[0-9]');
const _searchAliases = {
  'ayfon': 'iphone',
  'aifon': 'iphone',
  'makbuk': 'macbook',
  'syaomi': 'xiaomi',
  'syaomy': 'xiaomi',
  'siaomi': 'xiaomi',
  'huavey': 'huawei',
};

List<String> _searchWords(String text) => text
    .toLowerCase()
    .split(_wordSeparator)
    .map((word) {
      final latin = word.split('').map((letter) {
        final index = _cyrillic.indexOf(letter);
        return index < 0 ? letter : _latin[index];
      }).join();
      return _searchAliases[latin] ?? latin;
    })
    .where((word) => word.isNotEmpty)
    .toList(growable: false);

int? _suggestionScore(List<String> query, List<String> words) {
  if (query.isEmpty || words.isEmpty) return null;
  final compactQuery = query.join();
  final compactLabel = words.join();
  if (compactLabel == compactQuery) return 0;
  if (compactLabel.startsWith(compactQuery)) return 1;

  int? best;
  for (var start = 0; start + query.length <= words.length; start++) {
    final score = _scoreWordSequence(query, words, start);
    if (score == 2) return score;
    if (score != null) best = score;
  }
  return best;
}

int? _scoreWordSequence(List<String> query, List<String> words, int start) {
  var hasTypo = false;
  for (var index = 0; index < query.length; index++) {
    final term = query[index];
    final word = words[start + index];
    if (word == term || (index == query.length - 1 && word.startsWith(term))) {
      continue;
    }
    if (hasTypo ||
        term.length < 4 ||
        term.contains(_digit) ||
        !_oneEditApart(term, word)) {
      return null;
    }
    hasTypo = true;
  }
  return hasTypo ? 3 : 2;
}

bool _oneEditApart(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  final shorter = a.length <= b.length ? a : b;
  final longer = a.length <= b.length ? b : a;
  var index = 0;
  while (index < shorter.length && shorter[index] == longer[index]) {
    index++;
  }
  if (index == shorter.length) return true;
  if (shorter.length != longer.length) {
    return shorter.substring(index) == longer.substring(index + 1);
  }
  return shorter.substring(index + 1) == longer.substring(index + 1) ||
      (index + 1 < shorter.length &&
          shorter[index] == longer[index + 1] &&
          shorter[index + 1] == longer[index] &&
          shorter.substring(index + 2) == longer.substring(index + 2));
}

String? _otherKeyboardLayout(String query) {
  const latin = "qwertyuiop[]asdfghjkl;'zxcvbnm,.";
  const cyrillic = 'йцукенгшщзхъфывапролджэячсмитьбю';
  final value = query.toLowerCase();
  final hasLatin = value.contains(RegExp(r'[a-z]'));
  final hasCyrillic = value.contains(RegExp(r'[а-яё]'));
  if (hasLatin == hasCyrillic || value.length < 3) return null;

  final from = hasLatin ? latin : cyrillic;
  final to = hasLatin ? cyrillic : latin;
  return value.split('').map((letter) {
    final index = from.indexOf(letter);
    return index < 0 ? letter : to[index];
  }).join();
}
