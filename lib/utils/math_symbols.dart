/// Strips the LaTeX decoration of a symbol (`\sigma_{t}^{2}` -> `sigma`) and
/// returns an empty string when nothing is left.
String stripSymbolDecorations(String symbol) {
  var base = symbol.trim();
  base = base.replaceAll(RegExp(r'[_^]\{[^}]*\}'), '');
  base = base.replaceAll(RegExp(r'[_^].*$'), '');
  base = base.replaceAll(RegExp(r'[\\{}$]'), '').trim();
  return base;
}
