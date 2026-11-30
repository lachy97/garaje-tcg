/// Búsquedas sin distinguir mayúsculas ni tildes: "hector" encuentra
/// "Héctor" y "Hectór"; "pena", "Peña".
String foldSearch(String s) {
  const from = 'áàäâãéèëêíìïîóòöôõúùüûñçÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇ';
  const to = 'aaaaaeeeeiiiiooooouuuuncAAAAAEEEEIIIIOOOOOUUUUNC';
  final b = StringBuffer();
  for (final ch in s.runes) {
    final c = String.fromCharCode(ch);
    final i = from.indexOf(c);
    b.write(i >= 0 ? to[i] : c);
  }
  return b.toString().toLowerCase().trim();
}

/// ¿Alguno de [fields] contiene [query]? (sin mayúsculas ni tildes; vacío =
/// todo).
bool matchesSearch(String query, Iterable<String?> fields) {
  final q = foldSearch(query);
  if (q.isEmpty) return true;
  return fields.any((f) => f != null && foldSearch(f).contains(q));
}
