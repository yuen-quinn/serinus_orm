/// Offset-based page result.
final class Page<T> {
  final List<T> items;
  final int page;
  final int pageSize;
  final int total;

  const Page({
    required this.items,
    required this.page,
    required this.pageSize,
    required this.total,
  });

  int get pageCount =>
      total == 0 ? 0 : ((total - 1) ~/ pageSize) + 1;

  bool get hasNext => page < pageCount;

  bool get hasPrevious => page > 1;
}

/// Keyset/cursor-based page result.
final class CursorPage<T> {
  final List<T> items;

  /// Cursor to pass as `cursor` on the next request, or `null` at the end.
  final Object? nextCursor;

  final bool hasMore;

  const CursorPage({
    required this.items,
    required this.nextCursor,
    required this.hasMore,
  });
}
