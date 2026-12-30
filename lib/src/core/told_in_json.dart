/// Each value of the map [json] holds, by its key, as [read] reads it —
/// none where it holds no map: a file leaves an empty one out.
Map<String, T> eachToldIn<T>(
  Object? json,
  T Function(Object? json) read,
) => {
  for (final MapEntry(:key, :value)
      in (json as Map<String, dynamic>? ?? const {}).entries)
    key: read(value),
};
