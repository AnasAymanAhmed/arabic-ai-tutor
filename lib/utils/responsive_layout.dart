/// Width budgets shared by the chat header, the research controls and the
/// composer so a Xiaomi HyperOS floating window (~300–360 dp) never overflows.
class ResponsiveLayout {
  ResponsiveLayout._();

  /// Below this width the headers switch to their compact variant.
  static const double compactWidth = 360;

  static bool isCompact(double width) => width < compactWidth;

  static double composerPadding(double width) => isCompact(width) ? 6 : 12;

  static double composerRadius(double width) => isCompact(width) ? 22 : 28;

  /// Leaves room for the settings action and the menu affordances of the
  /// AppBar before the mode pill starts ellipsizing.
  static double titleBudget(double width) =>
      (width - (isCompact(width) ? 128 : 168)).clamp(96, 280);

  /// Vertical budget of the research controls strip under the AppBar.
  static double researchControlsHeight(double width) =>
      isCompact(width) ? 96 : 104;
}
