/// [now] in the place of [was], as a widget follows what stands over it from
/// one `didChangeDependencies` to the next: where it is another, [was] is
/// told the widget [leaves] it and [now] that it [joins].
T? followed<T extends Object>(
  T? was,
  T? now, {
  required void Function(T was) leaves,
  void Function(T now)? joins,
}) {
  if (!identical(was, now)) {
    if (was != null) {
      leaves(was);
    }
    if (now != null) {
      joins?.call(now);
    }
  }
  return now;
}
