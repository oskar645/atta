import 'dart:async';

import 'package:atta/src/models/listing.dart';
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
  });

  final ListingsService listings;
  final RecentSearchesService recentSearches;
  final String initialQuery;
  final ValueChanged<HomeSearchChoice>? onDesktopChoice;
  final VoidCallback? onDesktopFilters;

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
        final page = await widget.listings.getListingsPage(
          category: 'Все',
          search: query,
          limit: 50,
        );
        if (!mounted || request != _requestSerial) return;
        setState(() {
          _choices = _buildChoices(page.items, query);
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

  List<HomeSearchChoice> _buildChoices(List<Listing> items, String query) {
    final result = <HomeSearchChoice>[];
    final seen = <String>{};
    void add(String label, String category) {
      final text = label.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (text.isEmpty || category.isEmpty) return;
      final key = '${text.toLowerCase()}|$category';
      if (seen.add(key)) result.add(HomeSearchChoice(text, category));
    }

    for (final item in items) {
      final car = item.car;
      if (item.category == 'Авто' && car != null) {
        final brand = car.brand.trim();
        final model = car.model.trim();
        final generation = car.generation.trim();
        if (brand.isNotEmpty) add(brand, item.category);
        if (brand.isNotEmpty && model.isNotEmpty) {
          add('$brand $model', item.category);
          if (generation.isNotEmpty) {
            add('$brand $model $generation', item.category);
          }
        }
      }
      if (item.oemPartNumber?.trim().isNotEmpty == true) {
        add(item.oemPartNumber!, item.category);
      }
      add(item.title, item.category);
      if (result.length >= 36) break;
    }
    // Keep an explicit search action when every match was in a description.
    if (result.isEmpty && items.isNotEmpty) add(query, 'Все');
    return result.take(18).toList(growable: false);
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
    final query = _controller.text.trim();
    final colors = Theme.of(context).colorScheme;
    final chips = _choices.take(5).toList(growable: false);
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
                      if (chips.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final choice in chips)
                                ActionChip(
                                  label: Text(choice.query),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _choose(choice),
                                ),
                            ],
                          ),
                        ),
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
                            'Подсказок пока нет. Можно искать по написанному тексту.',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ),
                      ListTile(
                        leading: const Icon(Icons.search),
                        title: Text('Искать «$query»'),
                        onTap: () => _choose(HomeSearchChoice(query, 'Все')),
                      ),
                    ],
                  );
    if (!desktop) {
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          titleSpacing: 12,
          title: field,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Отмена'),
            ),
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
