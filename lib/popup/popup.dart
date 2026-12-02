import 'dart:math';

import '../regex.dart';
import '../string_ext.dart';
import 'fuzzy.dart';

/// A generic popup menu item.
class PopupItem<T> {
  /// Display text for this item.
  final String label;

  /// Optional secondary text (e.g., file path, description).
  final String? detail;

  /// The value associated with this item.
  final T value;

  const PopupItem({required this.label, this.detail, required this.value});
}

/// Callback when an item is selected.
typedef PopupSelectCallback<T> = void Function(PopupItem<T> item);

/// Callback when popup is cancelled.
typedef PopupCancelCallback = void Function();

/// Callback for typed text and filter-editing keys, in place of the filter.
typedef PopupInputCallback = void Function(String key);

/// Callback when filter text changes (for custom filtering).
typedef PopupFilterCallback<T> = List<PopupItem<T>> Function(
  List<PopupItem<T>> items,
  String filter,
);

/// A generic popup menu state.
class PopupState<T> {
  /// Title displayed at the top of the popup.
  final String title;

  /// All items (unfiltered).
  final List<PopupItem<T>> allItems;

  /// Currently visible items (after filtering).
  final List<PopupItem<T>> items;

  /// Currently selected index in [items].
  final int selectedIndex;

  /// Scroll offset (first visible item index).
  final int scrollOffset;

  /// Current filter text.
  final String filterText;

  /// Cursor position within filter text (offset).
  final int filterCursor;

  /// Callback when an item is selected.
  final PopupSelectCallback<T>? onSelect;

  /// Callback when an item is highlighted (selection changes).
  final PopupSelectCallback<T>? onHighlight;

  /// Callback when popup is cancelled.
  final PopupCancelCallback? onCancel;

  /// Custom filter function (optional).
  final PopupFilterCallback<T>? customFilter;

  /// Handles typed text and filter-editing keys (Backspace, Delete, Ctrl-W,
  /// filter cursor keys) instead of the filter, e.g. completion types into
  /// the buffer and sets the filter itself.
  final PopupInputCallback? onInput;

  /// Draw next to the buffer cursor, sized to the items, instead of centered.
  final bool atCursor;

  /// Rank equal matches in item order instead of shorter labels first, for
  /// items that are already ranked (completion).
  final bool keepOrder;

  /// Whether to show filter input.
  final bool showFilter;

  /// Maximum visible items (popup height).
  final int maxVisibleItems;

  /// Maximum width of the popup (null for auto-sizing).
  final int? maxWidth;

  const PopupState({
    required this.title,
    required this.allItems,
    required this.items,
    this.selectedIndex = 0,
    this.scrollOffset = 0,
    this.filterText = '',
    this.filterCursor = 0,
    this.onSelect,
    this.onHighlight,
    this.onCancel,
    this.customFilter,
    this.onInput,
    this.atCursor = false,
    this.keepOrder = false,
    this.showFilter = true,
    this.maxVisibleItems = 15,
    this.maxWidth,
  });

  /// Create initial popup state.
  factory PopupState.create({
    required String title,
    required List<PopupItem<T>> items,
    PopupSelectCallback<T>? onSelect,
    PopupSelectCallback<T>? onHighlight,
    PopupCancelCallback? onCancel,
    PopupFilterCallback<T>? customFilter,
    PopupInputCallback? onInput,
    bool atCursor = false,
    bool keepOrder = false,
    bool showFilter = true,
    int maxVisibleItems = 15,
    int? maxWidth,
  }) {
    return PopupState<T>(
      title: title,
      allItems: items,
      items: items,
      selectedIndex: 0,
      scrollOffset: 0,
      filterText: '',
      filterCursor: 0,
      onSelect: onSelect,
      onHighlight: onHighlight,
      onCancel: onCancel,
      customFilter: customFilter,
      onInput: onInput,
      atCursor: atCursor,
      keepOrder: keepOrder,
      showFilter: showFilter,
      maxVisibleItems: maxVisibleItems,
      maxWidth: maxWidth,
    );
  }

  /// Get currently selected item, or null if no items.
  PopupItem<T>? get selectedItem =>
      items.isNotEmpty && selectedIndex < items.length
      ? items[selectedIndex]
      : null;

  /// Invoke onSelect callback with the selected item (type-safe).
  void invokeSelect() {
    final item = selectedItem;
    if (item != null && onSelect != null) {
      onSelect!(item);
    }
  }

  /// Invoke onHighlight callback with the selected item (type-safe).
  void invokeHighlight() {
    final item = selectedItem;
    if (item != null && onHighlight != null) {
      onHighlight!(item);
    }
  }

  /// Create a copy with modified fields.
  PopupState<T> copyWith({
    String? title,
    List<PopupItem<T>>? allItems,
    List<PopupItem<T>>? items,
    int? selectedIndex,
    int? scrollOffset,
    String? filterText,
    int? filterCursor,
    PopupSelectCallback<T>? onSelect,
    PopupSelectCallback<T>? onHighlight,
    PopupCancelCallback? onCancel,
    PopupFilterCallback<T>? customFilter,
    PopupInputCallback? onInput,
    bool? atCursor,
    bool? keepOrder,
    bool? showFilter,
    int? maxVisibleItems,
    int? maxWidth,
  }) {
    return PopupState<T>(
      title: title ?? this.title,
      allItems: allItems ?? this.allItems,
      items: items ?? this.items,
      selectedIndex: selectedIndex ?? this.selectedIndex,
      scrollOffset: scrollOffset ?? this.scrollOffset,
      filterText: filterText ?? this.filterText,
      filterCursor: filterCursor ?? this.filterCursor,
      onSelect: onSelect ?? this.onSelect,
      onHighlight: onHighlight ?? this.onHighlight,
      onCancel: onCancel ?? this.onCancel,
      customFilter: customFilter ?? this.customFilter,
      onInput: onInput ?? this.onInput,
      atCursor: atCursor ?? this.atCursor,
      keepOrder: keepOrder ?? this.keepOrder,
      showFilter: showFilter ?? this.showFilter,
      maxVisibleItems: maxVisibleItems ?? this.maxVisibleItems,
      maxWidth: maxWidth ?? this.maxWidth,
    );
  }

  /// Move selection down (wraps to top when at bottom).
  PopupState<T> moveDown() {
    if (items.isEmpty) return this;
    final newIndex = (selectedIndex + 1) % items.length;
    var newScroll = scrollOffset;
    if (newIndex == 0) {
      // Wrapped to top
      newScroll = 0;
    } else if (newIndex >= scrollOffset + maxVisibleItems) {
      // Scroll down if selection goes below visible area
      newScroll = newIndex - maxVisibleItems + 1;
    }
    return copyWith(selectedIndex: newIndex, scrollOffset: newScroll);
  }

  /// Move selection up (wraps to bottom when at top).
  PopupState<T> moveUp() {
    if (items.isEmpty) return this;
    final newIndex = (selectedIndex - 1 + items.length) % items.length;
    var newScroll = scrollOffset;
    if (newIndex == items.length - 1 && selectedIndex == 0) {
      // Wrapped to bottom
      newScroll = (newIndex - maxVisibleItems + 1).clamp(0, newIndex);
    } else if (newIndex < scrollOffset) {
      // Scroll up if selection goes above visible area
      newScroll = newIndex;
    }
    return copyWith(selectedIndex: newIndex, scrollOffset: newScroll);
  }

  /// Move selection to top.
  PopupState<T> moveToTop() {
    if (items.isEmpty) return this;
    return copyWith(selectedIndex: 0, scrollOffset: 0);
  }

  /// Move selection to bottom.
  PopupState<T> moveToBottom() {
    if (items.isEmpty) return this;
    final newIndex = items.length - 1;
    final newScroll = (newIndex - maxVisibleItems + 1).clamp(0, newIndex);
    return copyWith(selectedIndex: newIndex, scrollOffset: newScroll);
  }

  /// Move selection down by half a page (Ctrl+D style).
  PopupState<T> pageDown() {
    if (items.isEmpty) return this;
    final halfPage = (maxVisibleItems ~/ 2).clamp(1, maxVisibleItems);
    return scrollViewport(halfPage);
  }

  /// Move selection up by half a page (Ctrl+U style).
  PopupState<T> pageUp() {
    if (items.isEmpty) return this;
    final halfPage = (maxVisibleItems ~/ 2).clamp(1, maxVisibleItems);
    return scrollViewport(-halfPage);
  }

  /// Set the number of visible rows (as drawn) and adjust [scrollOffset] so
  /// the selected item is visible.
  PopupState<T> withVisibleRows(int rows) {
    final maxScroll = max(0, items.length - rows);
    var scroll = scrollOffset.clamp(0, maxScroll);
    if (selectedIndex < scroll) scroll = selectedIndex;
    if (selectedIndex >= scroll + rows) scroll = selectedIndex - rows + 1;
    if (rows == maxVisibleItems && scroll == scrollOffset) return this;
    return copyWith(maxVisibleItems: rows, scrollOffset: scroll);
  }

  /// Scroll viewport by delta lines.
  PopupState<T> scrollViewport(int delta) {
    if (items.isEmpty) return this;

    final maxScroll = max(0, items.length - maxVisibleItems);
    final newScroll = (scrollOffset + delta).clamp(0, maxScroll);
    final newIndex = (selectedIndex + delta).clamp(0, items.length - 1);

    return copyWith(selectedIndex: newIndex, scrollOffset: newScroll);
  }

  /// Update filter and re-filter items.
  PopupState<T> setFilter(String newFilter, {int? cursor}) {
    final filteredItems = _filterItems(newFilter);
    return copyWith(
      filterText: newFilter,
      filterCursor: cursor ?? newFilter.length,
      items: filteredItems,
      selectedIndex: 0,
      scrollOffset: 0,
    );
  }

  /// Replace all items (e.g. as a background scan finds more), keeping the
  /// current filter and selection.
  PopupState<T> withItems(List<PopupItem<T>> newItems) {
    final copy = copyWith(allItems: newItems);
    final filtered = copy._filterItems(filterText);
    return copy.copyWith(
      items: filtered,
      selectedIndex: selectedIndex.clamp(0, max(0, filtered.length - 1)),
    );
  }

  /// Insert [text] (a typed character or pasted content) into the filter at
  /// the cursor position.
  PopupState<T> addFilterText(String text) {
    final newText =
        filterText.substring(0, filterCursor) +
        text +
        filterText.substring(filterCursor);
    return setFilter(newText, cursor: filterCursor + text.length);
  }

  /// Remove grapheme cluster before cursor from filter.
  PopupState<T> removeFilterChar() {
    if (filterText.isEmpty || filterCursor == 0) return this;
    final prevCursor = filterText.prevGraphemeAt(filterCursor);
    final newText =
        filterText.substring(0, prevCursor) +
        filterText.substring(filterCursor);
    return setFilter(newText, cursor: prevCursor);
  }

  /// Remove grapheme cluster after cursor from filter.
  PopupState<T> removeFilterCharForward() {
    if (filterCursor >= filterText.length) return this;
    final nextCursor = filterText.nextGraphemeAt(filterCursor);
    final newText =
        filterText.substring(0, filterCursor) +
        filterText.substring(nextCursor);
    return setFilter(newText, cursor: filterCursor);
  }

  /// Remove the word before cursor from filter (Ctrl-W): trailing whitespace,
  /// then a run of word characters or a run of other non-blank characters.
  PopupState<T> removeFilterWord() {
    if (filterCursor == 0) return this;
    var start = filterCursor;
    bool? word;
    while (start > 0) {
      final prev = filterText.prevGraphemeAt(start);
      final g = filterText.substring(prev, start);
      if (g.trim().isEmpty) {
        if (word != null) break;
      } else {
        final isWord = Regex.wordChar.hasMatch(
          String.fromCharCode(g.runes.first),
        );
        word ??= isWord;
        if (isWord != word) break;
      }
      start = prev;
    }
    final newText =
        filterText.substring(0, start) + filterText.substring(filterCursor);
    return setFilter(newText, cursor: start);
  }

  /// Move filter cursor left by one grapheme cluster.
  PopupState<T> moveFilterCursorLeft() {
    if (filterCursor == 0) return this;
    return copyWith(filterCursor: filterText.prevGraphemeAt(filterCursor));
  }

  /// Move filter cursor right by one grapheme cluster.
  PopupState<T> moveFilterCursorRight() {
    if (filterCursor >= filterText.length) return this;
    return copyWith(filterCursor: filterText.nextGraphemeAt(filterCursor));
  }

  /// Move filter cursor to start.
  PopupState<T> moveFilterCursorToStart() {
    if (filterCursor == 0) return this;
    return copyWith(filterCursor: 0);
  }

  /// Move filter cursor to end.
  PopupState<T> moveFilterCursorToEnd() {
    if (filterCursor >= filterText.length) return this;
    return copyWith(filterCursor: filterText.length);
  }

  /// Offsets in [item]'s label matched by the filter, for highlighting.
  /// Empty with a custom filter, which may not match by characters.
  List<int> matchPositions(PopupItem<T> item) {
    if (filterText.isEmpty || customFilter != null) return const [];
    return fuzzyPositions(item.label, filterText);
  }

  /// Filter items based on filter text.
  List<PopupItem<T>> _filterItems(String filter) {
    if (filter.isEmpty) return allItems;
    return customFilter?.call(allItems, filter) ??
        fuzzyFilter(allItems, filter, keepOrder: keepOrder);
  }
}
