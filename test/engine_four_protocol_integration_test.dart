import 'dart:io';

import 'package:arabic_ai_tutor/services/academic_high_pipeline.dart';
import 'package:arabic_ai_tutor/services/engines/experiments_engine.dart';
import 'package:arabic_ai_tutor/services/python_runner_service.dart';
import 'package:arabic_ai_tutor/services/research_ir_compiler.dart';
import 'package:flutter_test/flutter_test.dart';

/// Executes the generated 10-pillar protocol in a real CPython interpreter when
/// numpy/scipy/matplotlib are installed on the host. It is the only way to prove
/// the emitted script is not merely well-formed Dart text: the gradient check,
/// the three 200 DPI figures and the `__METRICS_JSON__` payload must be real.
void main() {
  test(
    'the generated protocol runs end-to-end and prints executed evidence',
    () async {
      final python = _pythonExecutable();
      if (python == null) {
        // The host has no CPython; the WebView runner covers the device path.
        return;
      }
      final probe = await Process.run(python, [
        '-c',
        'import numpy, scipy, matplotlib; print("ok")',
      ]);
      if (probe.exitCode != 0) return;

      final script = const ExperimentsEngine().buildProtocolScript(
        contract: const ModelContract(
          modelForm: 'additive state-space',
          observationEquation: r'y_t = \theta_t + \epsilon_t',
        ),
        isEnglish: true,
        ir: const ResearchIr(
          topic: 'seasonal forecasting',
          hypotheses: [
            ResearchHypothesis(
              id: 'H1',
              statement: 'The structural model lowers the RMSE.',
              targetMetric: 'RMSE',
              expectedEffect: 'lower',
              falsificationCriterion: 'falsified when RMSE gain < 5%',
            ),
          ],
          baselines: [
            BaselineMethod(name: 'Naive random walk'),
            BaselineMethod(name: 'Seasonal naive'),
            BaselineMethod(name: 'AR(2) OLS'),
          ],
        ),
        data: ExperimentDataSource.syntheticSeries,
      );
      final directory = await Directory.systemTemp.createTemp('engine4_it_');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/protocol.py');
      await file.writeAsString(script);

      final result = await Process.run(
        python,
        [file.path],
        workingDirectory: directory.path,
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final stdout = result.stdout.toString();
      expect(stdout, contains('[PASS] Gradient Check Error'));
      expect(stdout, contains('__METRICS_JSON__'));
      expect(
        RegExp(r'\[(CONFIRMED|FALSIFIED)\] H1').hasMatch(stdout),
        isTrue,
      );
      final payload = const ExperimentsEngine().parseProtocolMetrics(stdout);
      expect(payload['seed'], 42);
      expect(payload['gradient_check'], isA<Map>());
      expect((payload['gradient_check'] as Map)['passed'], isTrue);
      expect(payload['baselines'], hasLength(3));
      expect(payload['ablations'], hasLength(3));
      expect(payload['hypotheses'], hasLength(1));
      for (final name in publicationFigureNames) {
        expect(File('${directory.path}/$name').existsSync(), isTrue);
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

String? _pythonExecutable() {
  for (final candidate in const [
    '/usr/local/bin/python3',
    '/usr/bin/python3',
    'python3',
  ]) {
    if (candidate.contains('/') && !File(candidate).existsSync()) continue;
    return candidate;
  }
  return null;
}
