/// Every action id a research card can emit through `onResearchAction`.
///
/// Single source of truth: the widgets, `main.dart` and `ChatController` all
/// compare against these constants instead of retyping the literal.
abstract final class ResearchExportAction {
  static const editPlan = 'edit-plan';
  static const executePlan = 'execute-plan';
  static const approvePlan = 'approve-plan';
  static const stopResearch = 'stop-research';
  static const resumeMissing = 'resume-missing';
  static const extendEvidence = 'extend-evidence';
  static const exportPdf = 'export-pdf';
  static const exportPdfStandard = 'export-pdf-standard';
  static const exportPdfLuxury = 'export-pdf-luxury';
  static const exportWord = 'export-word';
  static const shareFile = 'share-file';
}
