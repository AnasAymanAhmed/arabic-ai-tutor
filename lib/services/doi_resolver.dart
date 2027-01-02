/// DOI existence verification for the bibliography.
///
/// `ResearchText.referenceDoi()` only parses a DOI out of a reference string;
/// nothing ever checked that the DOI exists, so a model-invented identifier
/// reached the printed bibliography. This resolver asks the doi.org handle API
/// once per cited DOI, in parallel and with a hard timeout, and the pruner drops
/// the reference whose DOI answers `404`.
///
/// The network is never allowed to block an export: a timeout or a transport
/// error is fail-open (the reference is kept and marked unverified in the
/// developer report).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../utils/app_log.dart';
import '../utils/research_text.dart';

/// One DOI verdict: `true` exists, `false` does not, `null` unknown (fail-open).
typedef DoiVerdicts = Map<String, bool?>;

/// The verifier contract, so tests can supply a fake resolver.
abstract class DoiVerifier {
  Future<bool?> exists(String doi);
}

/// Resolves DOIs against `https://doi.org/api/handles/<doi>`.
class DoiResolver implements DoiVerifier {
  DoiResolver({
    this.timeout = const Duration(seconds: 2),
    HttpClient Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? HttpClient.new;

  final Duration timeout;
  final HttpClient Function() _clientFactory;

  /// In-memory cache keyed by the normalised DOI; `null` means "unknown", and
  /// an unknown verdict is not retried during the same run.
  final Map<String, bool?> _cache = {};

  /// The normalised form used as the cache key and the API path.
  static String normalise(String doi) {
    var value = doi.trim().toLowerCase();
    value = value.replaceFirst(RegExp(r'^https?://(?:dx\.)?doi\.org/'), '');
    value = value.replaceFirst(RegExp(r'^doi:\s*'), '');
    return value.replaceFirst(RegExp(r'^[.,;]+'), '').replaceFirst(
      RegExp(r'[.,;]+$'),
      '',
    );
  }

  @override
  Future<bool?> exists(String doi) async {
    final key = normalise(doi);
    if (key.isEmpty) return null;
    if (_cache.containsKey(key)) return _cache[key];
    final client = _clientFactory()..connectionTimeout = timeout;
    bool? verdict;
    try {
      final request = await client
          .getUrl(Uri.https('doi.org', '/api/handles/$key'))
          .timeout(timeout);
      final response = await request.close().timeout(timeout);
      await response.drain<void>().timeout(timeout);
      verdict = switch (response.statusCode) {
        >= 200 && < 300 => true,
        404 || 410 => false,
        _ => null,
      };
    } on Object catch (error) {
      // Fail-open: the export must never depend on the network.
      AppLog.info('doi', 'DOI lookup failed for $key: $error');
      verdict = null;
    } finally {
      try {
        client.close(force: true);
      } on Object {
        // Already closed.
      }
    }
    _cache[key] = verdict;
    return verdict;
  }

  /// Verifies every DOI with at most [maxConcurrent] requests in flight.
  Future<DoiVerdicts> verifyAll(
    Iterable<String> dois, {
    int maxConcurrent = 8,
  }) async {
    final keys = <String>{
      for (final doi in dois)
        if (normalise(doi).isNotEmpty) normalise(doi),
    }.toList();
    final verdicts = <String, bool?>{};
    var cursor = 0;
    Future<void> worker() async {
      while (cursor < keys.length) {
        final index = cursor++;
        final key = keys[index];
        verdicts[key] = await exists(key);
      }
    }

    final workers = <Future<void>>[
      for (var i = 0; i < maxConcurrent.clamp(1, 32); i++) worker(),
    ];
    await Future.wait(workers);
    return verdicts;
  }
}

/// The developer-facing outcome of one DOI verification pass.
class DoiAuditReport {
  const DoiAuditReport({
    this.checked = 0,
    this.resolved = 0,
    this.missing = 0,
    this.unverified = 0,
    this.dropped = const [],
    this.unknown = const [],
    this.remap = const {},
  });

  static const DoiAuditReport empty = DoiAuditReport();

  final int checked;
  final int resolved;
  final int missing;
  final int unverified;

  /// DOIs that answered 404 — their references were removed.
  final List<String> dropped;

  /// DOIs whose verdict could not be established (fail-open, kept).
  final List<String> unknown;

  /// Old bibliography number → new number for the surviving entries.
  final Map<int, int> remap;

  bool get isClean => missing == 0 && unverified == 0;

  String summary({required bool isEnglish}) => isEnglish
      ? 'DOI verification: $checked checked · $resolved resolved · '
            '$missing missing (dropped) · $unverified unverified (kept)'
      : 'التحقق من DOI: $checked مفحوص · $resolved موجود · '
            '$missing غير موجود (محذوف) · $unverified غير مؤكد (مُبقى)';

  Map<String, dynamic> toJson() => {
    'checked': checked,
    'resolved': resolved,
    'missing': missing,
    'unverified': unverified,
    'dropped': dropped,
    'unknown': unknown,
    'remap': {for (final entry in remap.entries) '${entry.key}': entry.value},
  };
}

/// Drops the references whose DOI does not exist and keeps the bibliography
/// contiguous `1..k`.
class DoiReferencePruner {
  const DoiReferencePruner({
    this.verifier,
    this.maxConcurrent = 8,
    this.maxReferences = 250,
  });

  final DoiVerifier? verifier;
  final int maxConcurrent;

  /// Upper bound on verified entries so a pathological bibliography cannot
  /// keep the export alive.
  final int maxReferences;

  static final RegExp _heading = RegExp(
    r'^#{1,4}\s*(?:📚\s*)?(?:قائمة\s+)?(?:المصادر\s+والمراجع(?:\s+الموثقة)?|'
    r'المراجع\s+والمصادر|المراجع|المصادر|'
    r'References(?:\s*(?:&|and)\s*Verified\s+Sources)?|Bibliography|'
    r'Works\s+Cited)[^\n]*$',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _entryMarker = RegExp(r'^\s*\[(\d{1,4})\]');
  static final RegExp _citation = RegExp(r'\[(\d{1,4})\](?!\()');

  Future<({String text, DoiAuditReport report})> prune(
    String markdown, {
    required bool isEnglish,
  }) async {
    final headings = _heading.allMatches(markdown).toList();
    if (headings.isEmpty) {
      return (text: markdown, report: DoiAuditReport.empty);
    }
    final heading = headings.last;
    final head = markdown.substring(0, heading.start);
    final headingLine = markdown.substring(heading.start, heading.end);
    final entries = _parseEntries(markdown.substring(heading.end));
    if (entries.isEmpty) {
      return (text: markdown, report: DoiAuditReport.empty);
    }
    final cited = _citedNumbers(head);
    final targets = <String>{
      for (final entry in entries.take(maxReferences))
        if (cited.contains(entry.number))
          if (ResearchText.referenceDoi(entry.text) case final doi?) doi,
    };
    if (targets.isEmpty) {
      return (text: markdown, report: DoiAuditReport.empty);
    }
    final verifier = this.verifier ?? DoiResolver();
    final verdicts = verifier is DoiResolver
        ? await verifier.verifyAll(targets, maxConcurrent: maxConcurrent)
        : {
            for (final doi in targets) doi: await verifier.exists(doi),
          };

    final dropped = <String>[];
    final unknown = <String>[];
    final remap = <int, int>{};
    final removed = <int>{};
    final kept = <({int number, String text})>[];
    for (final entry in entries) {
      final doi = ResearchText.referenceDoi(entry.text);
      if (doi != null && verdicts.containsKey(doi)) {
        final exists = verdicts[doi];
        if (exists == false) {
          dropped.add(doi);
          removed.add(entry.number);
          continue;
        }
        if (exists == null) unknown.add(doi);
      }
      final next = kept.length + 1;
      if (next != entry.number) remap[entry.number] = next;
      kept.add((number: next, text: entry.text));
    }
    if (dropped.isEmpty && remap.isEmpty && unknown.isEmpty) {
      return (
        text: markdown,
        report: DoiAuditReport(
          checked: targets.length,
          resolved: targets.length,
        ),
      );
    }
    final report = DoiAuditReport(
      checked: targets.length,
      resolved: targets.length - dropped.length - unknown.length,
      missing: dropped.length,
      unverified: unknown.length,
      dropped: dropped,
      unknown: unknown,
      remap: remap,
    );
    if (dropped.isEmpty) {
      return (text: markdown, report: report);
    }
    final rebuilt = StringBuffer()
      ..write(_remapBodyCitations(head, remap, removed))
      ..write(headingLine)
      ..writeln()
      ..writeln();
    for (var index = 0; index < kept.length; index++) {
      final entry = kept[index];
      if (index > 0) rebuilt.writeln();
      rebuilt.writeln(_renumberEntry(entry.text, entry.number));
    }
    return (text: rebuilt.toString(), report: report);
  }

  static List<({int number, String text})> _parseEntries(String block) {
    final entries = <({int number, String text})>[];
    for (final chunk in block.split(RegExp(r'\n\s*\n'))) {
      final text = chunk.trim();
      if (text.isEmpty) continue;
      final match = _entryMarker.firstMatch(text);
      if (match == null) continue;
      entries.add((number: int.tryParse(match.group(1)!) ?? 0, text: text));
    }
    return [
      for (final entry in entries)
        if (entry.number > 0) entry,
    ];
  }

  /// The bibliography numbers the body actually cites (fenced code excluded).
  static Set<int> _citedNumbers(String body) {
    final numbers = <int>{};
    var inFence = false;
    for (final line in body.replaceAll('\r\n', '\n').split('\n')) {
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      for (final match in _citation.allMatches(line)) {
        final value = int.tryParse(match.group(1)!);
        if (value != null && !(value >= 1900 && value <= 2100)) {
          numbers.add(value);
        }
      }
    }
    return numbers;
  }

  /// Applies [remap] to the in-text markers; a citation of a dropped reference
  /// loses its marker (the claim stays, the missing evidence does not).
  static String _remapBodyCitations(
    String body,
    Map<int, int> remap,
    Set<int> removed,
  ) {
    final lines = body.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      var droppedAny = false;
      final rewritten = line.replaceAllMapped(_citation, (match) {
        final value = int.tryParse(match.group(1)!) ?? 0;
        if (value >= 1900 && value <= 2100) return match.group(0)!;
        if (removed.contains(value)) {
          droppedAny = true;
          return '';
        }
        final target = remap[value];
        if (target != null) return '[$target]';
        // A survivor that kept its number leaves no remap entry.
        return match.group(0)!;
      });
      lines[index] = droppedAny
          ? rewritten.replaceAll(RegExp(r'[ \t]+([.,;:])'), r'$1')
          : rewritten;
    }
    return lines.join('\n');
  }

  /// Rewrites the leading `[n]` of an entry to [number].
  static String _renumberEntry(String entry, int number) {
    final match = _entryMarker.firstMatch(entry);
    if (match == null) return entry;
    return '[$number]${entry.substring(match.end)}';
  }
}

/// Convenience wrapper used by the pipeline.
Future<({String text, DoiAuditReport report})> pruneUnresolvableDoiReferences(
  String markdown, {
  required bool isEnglish,
  DoiVerifier? verifier,
  int maxConcurrent = 8,
}) => DoiReferencePruner(
  verifier: verifier,
  maxConcurrent: maxConcurrent,
).prune(markdown, isEnglish: isEnglish);

/// True when [text] carries at least one DOI, so the network is never touched
/// for a bibliography without identifiers.
bool hasDoiReference(String text) => RegExp(
  r'10\.\d{4,9}/\S+',
).hasMatch(text);
