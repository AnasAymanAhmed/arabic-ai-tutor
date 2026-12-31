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

  /// SambaNova Cloud serves the same open weights on its own fast inference
  /// stack; `DeepSeek-R1` leads the heavy class, the Llama instruct model
  /// leads the light class.
  static const List<String> sambaNovaHeavyModels = [
    'DeepSeek-R1',
    'Meta-Llama-3.3-70B-Instruct',
  ];

  static const List<String> sambaNovaLightModels = [
    'Meta-Llama-3.3-70B-Instruct',
    'DeepSeek-R1',
  ];

  static const List<String> mistralHeavyModels = [
    'mistral-large-latest',
    'codestral-latest',
  ];

  static const List<String> mistralLightModels = [
    'mistral-large-latest',
    'codestral-latest',
  ];

  /// OpenAI-compatible chat-completions endpoint of each provider. `google`
  /// uses its own generateContent API, so it has no entry here.
  static const Map<ResearchProvider, String> chatCompletionEndpoints = {
    ResearchProvider.groq: 'https://api.groq.com/openai/v1/chat/completions',
    ResearchProvider.openRouter:
        'https://openrouter.ai/api/v1/chat/completions',
    ResearchProvider.sambaNova:
        'https://api.sambanova.ai/v1/chat/completions',
    ResearchProvider.mistral: 'https://api.mistral.ai/v1/chat/completions',
  };

  /// Provider identifier used in logs, checkpoints and health keys.
  static String label(ResearchProvider provider) => switch (provider) {
    ResearchProvider.google => 'google',
    ResearchProvider.groq => 'groq',
    ResearchProvider.openRouter => 'openrouter',
    ResearchProvider.sambaNova => 'sambanova',
    ResearchProvider.mistral => 'mistral',
  };

  /// SambaNova rejects `response_format` for several of its hosted models, so
  /// the JSON mode field is only sent to providers that accept it.
  static bool supportsJsonResponse(ResearchProvider provider) =>
      provider != ResearchProvider.sambaNova;

  /// Provider preference per class. Google serves the fast
  /// `gemini-3.5-flash-lite` model, so it leads the light class and closes the
  /// heavy class. SambaNova and Mistral are appended so the original three
  /// keep their exact priority.
  static List<ResearchProvider> preference(ResearchTaskClass task) =>
      task == ResearchTaskClass.heavy
      ? const [
          ResearchProvider.openRouter,
          ResearchProvider.groq,
          ResearchProvider.google,
          ResearchProvider.sambaNova,
          ResearchProvider.mistral,
        ]
      : const [
          ResearchProvider.google,
          ResearchProvider.groq,
          ResearchProvider.openRouter,
          ResearchProvider.sambaNova,
          ResearchProvider.mistral,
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

  static List<String> sambaNovaModels(ResearchTaskClass task) =>
      task == ResearchTaskClass.heavy
      ? sambaNovaHeavyModels
      : sambaNovaLightModels;

  static List<String> mistralModels(ResearchTaskClass task) =>
      task == ResearchTaskClass.heavy ? mistralHeavyModels : mistralLightModels;

  /// Every model a provider tries, in routing order.
  static List<String> modelsFor(ResearchProvider provider, ResearchTaskClass task) =>
      switch (provider) {
        ResearchProvider.google => const [],
        ResearchProvider.groq => groqModels(task),
        ResearchProvider.openRouter => openRouterModels(task),
        ResearchProvider.sambaNova => sambaNovaModels(task),
        ResearchProvider.mistral => mistralModels(task),
      };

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
