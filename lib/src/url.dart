/// Joins [path] onto [base]'s path instead of replacing it, which is what
/// [Uri.resolve] would do: a base of `https://api.example.com/v1` and a path
/// of `/items` gives `https://api.example.com/v1/items`. Query parameters
/// already on the base are kept, and [query]'s are appended after them.
Uri buildUrl(Uri base, String path, Map<String, Object?> query) {
  final basePath = base.path.replaceFirst(RegExp(r"/+$"), "");
  final relativePath = path.replaceFirst(RegExp(r"^/+"), "");
  final joined = relativePath.isEmpty
      ? (basePath.isEmpty ? "/" : basePath)
      : "$basePath/$relativePath";

  final added = <String, List<String>>{};
  for (final MapEntry(:key, :value) in query.entries) {
    switch (value) {
      case null:
        continue;
      case Iterable<Object?> items:
        added.putIfAbsent(key, () => []).addAll([
          for (final item in items) _queryText(key, item),
        ]);
      default:
        added.putIfAbsent(key, () => []).add(_queryText(key, value));
    }
  }

  // Rebuilding the query from queryParametersAll rewrites a bare `?flag` as
  // `?flag=`, so the base's query is only touched when there is something to
  // add to it.
  if (added.isEmpty) {
    return base.replace(path: joined);
  }
  final params = {
    for (final MapEntry(:key, :value) in base.queryParametersAll.entries)
      key: [...value],
  };
  for (final MapEntry(:key, :value) in added.entries) {
    params.putIfAbsent(key, () => []).addAll(value);
  }
  return base.replace(path: joined, queryParameters: params);
}

String _queryText(String key, Object? value) => switch (value) {
  String() => value,
  num() || bool() => "$value",
  _ => throw ArgumentError.value(
    value,
    "query[\"$key\"]",
    "must be a String, num or bool, or an Iterable of them",
  ),
};
