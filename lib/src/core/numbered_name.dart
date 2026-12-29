/// [name] read as [prefix], a whole number, a colon and the rest — null for
/// one that is not. The number stands before the rest, not after it, so that
/// no name of somebody else's is read as holding one.
({int number, String rest})? numberedName(String name, String prefix) {
  if (!name.startsWith(prefix)) {
    return null;
  }
  final colon = name.indexOf(':', prefix.length);
  final number = colon < 0
      ? null
      : int.tryParse(name.substring(prefix.length, colon));
  return number == null
      ? null
      : (number: number, rest: name.substring(colon + 1));
}
