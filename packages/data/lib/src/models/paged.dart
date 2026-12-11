/// 페이지 단위 목록 응답: `{"items": [...], "next_page": 2 | null}`.
///
/// [nextPage]가 null이면 마지막 페이지다. 서버가 주면 [page]/[total]도 채운다.
class PagedResult<T> {
  const PagedResult({required this.items, this.nextPage, this.page, this.total});

  /// [itemFromJson]으로 항목을 바꾼다. 키 이름이 다르면 [itemsKey]/[nextPageKey]로 지정.
  factory PagedResult.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic> json) itemFromJson, {
    String itemsKey = 'items',
    String nextPageKey = 'next_page',
  }) {
    final raw = json[itemsKey];
    final next = json[nextPageKey];
    final page = json['page'];
    final total = json['total'];
    return PagedResult(
      items: [
        if (raw is List)
          for (final e in raw) itemFromJson(Map<String, dynamic>.from(e as Map)),
      ],
      nextPage: next is num ? next.toInt() : null,
      page: page is num ? page.toInt() : null,
      total: total is num ? total.toInt() : null,
    );
  }

  final List<T> items;
  final int? nextPage;

  /// 이 응답의 페이지 번호 (1부터)
  final int? page;

  /// 전체 항목 수 (서버가 주는 경우)
  final int? total;

  bool get hasMore => nextPage != null;

  /// [page]/[total]은 값이 있을 때만 넣는다.
  Map<String, dynamic> toJson(Map<String, dynamic> Function(T item) itemToJson) => {
        'items': [for (final e in items) itemToJson(e)],
        'next_page': nextPage,
        'page': ?page,
        'total': ?total,
      };

  /// 다음 페이지를 뒤에 이어 붙인 결과 (무한 스크롤용)
  PagedResult<T> append(PagedResult<T> next) => PagedResult(
        items: [...items, ...next.items],
        nextPage: next.nextPage,
        page: next.page,
        total: next.total ?? total,
      );
}
