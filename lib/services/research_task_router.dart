import 'research_search_providers.dart';

/// How much reasoning a pipeline task actually needs.
enum ResearchTaskClass {
  /// Query building, citation filtering, planning, notation sheets, patching
  /// and the executive summary: latency matters more than depth.
  light,

  /// Formal mathematics, the Python simulation and its self-healing loop:
  /// depth matters more than latency.
  heavy,
}

/// Dynamic task-complexity routing.
///
/// The same provider pool serves both classes; only the provider preference and
/// the model order change. Key rotation, key storage and the provider fallback
/// order stay exactly as `ResearchKeys` defines them.
class ResearchTaskRouter {
  const ResearchTaskRouter();

  static const List<String> openRouterHeavyModels = [
    'deepseek/deepseek-r1:free',
    'meta-llama/llama-3.3-70b-instruct:free',
    'google/gemma-3-27b-it:free',
    'openrouter/free',
  ];

  static const List<String> openRouterLightModels = [
    'openrouter/free',
    'google/gemma-3-27b-it:free',
    'meta-llama/llama-3.3-70b-instruct:free',
  ];

  static const List<String> groqHeavyModels = [
    'llama-3.3-70b-versatile',
    'llama-3.1-8b-instant',
  ];

  static const List<String> groqLightModels = [
    'llama-3.1-8b-instant',
    'llama-3.3-70b-versatile',
  ];

  /// Provider preference per class. Google serves the fast
  /// `gemini-3.5-flash-lite` model, so it leads the light class and closes the
  /// heavy class.
  static List<ResearchProvider> preference(ResearchTaskClass task) =>
      task == ResearchTaskClass.heavy
      ? const [
          ResearchProvider.openRouter,
          ResearchProvider.groq,
          ResearchProvider.google,
        ]
      : const [
          ResearchProvider.google,
          ResearchProvider.groq,
          ResearchProvider.openRouter,
        ];

  /// First available provider for [task], or `null` when the pool is empty.
  static ResearchProvider? providerFor(
    List<ResearchProvider> available,
    ResearchTaskClass task,
  ) {
    if (available.isEmpty) return null;
    for (final provider in preference(task)) {
      if (available.contains(provider)) return provider;
    }
    return available.first;
  }

  static bool isHighCapacityAvailable(List<ResearchProvider> available) =>
      available.contains(ResearchProvider.openRouter) ||
      available.contains(ResearchProvider.groq);

  static List<String> openRouterModels(
    ResearchTaskClass task, {
    String? pinned,
  }) => [
    if (pinned != null && pinned.isNotEmpty) pinned,
    ...(task == ResearchTaskClass.heavy
        ? openRouterHeavyModels
        : openRouterLightModels).where((model) => model != pinned),
  ];

  static List<String> groqModels(ResearchTaskClass task) =>
      task == ResearchTaskClass.heavy ? groqHeavyModels : groqLightModels;

  /// Engine 3 (Formal Math) and Engine 4 (simulation + self-healing) always run
  /// heavy; the literature and conclusion sections of the same pipeline run
  /// light.
  static ResearchTaskClass classForChapter(
    int index, {
    required int chapterCount,
  }) {
    final codeIndex = chapterCount >= 11 ? 9 : 5;
    if (index >= 2 && index <= codeIndex) return ResearchTaskClass.heavy;
    return ResearchTaskClass.light;
  }
}
