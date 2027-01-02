/// The export name is derived from the locked research topic.
///
/// The audited report was saved as `Academic_Research_Report_1.pdf` — a generic
/// placeholder, a numeric suffix nobody asked for and no trace of the topic. The
/// name now comes from the topic itself: markup stripped, stop words of both
/// languages dropped, the first eight significant words kept, Latin Title_Cased
/// and Arabic untouched.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/models/research_pdf_style.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';

void main() {
  test('an English topic, an Arabic-only topic, a topic with punctuation and '
      'math, and a two-word topic each name the file exactly', () {
    expect(
      ResearchExportService.exportFileName(
        title: 'Hierarchical Bayesian Tensor Forecasting of Short-Term Load',
        style: ResearchPdfStyle.standard,
      ),
      'Hierarchical_Bayesian_Tensor_Forecasting_Short_Term_Load_Standard.pdf',
    );
    expect(
      ResearchExportService.exportFileName(
        title: 'نمذجة السلاسل الزمنية الهرمية',
        style: ResearchPdfStyle.luxury,
      ),
      'نمذجة_السلاسل_الزمنية_الهرمية_Luxury.pdf',
    );
    expect(
      ResearchExportService.exportFileName(
        title: r'Spatio-Temporal Tensor Decomposition (STTD) of $\mathcal{L}$-jumps',
        style: ResearchPdfStyle.standard,
      ),
      'Spatio_Temporal_Tensor_Decomposition_STTD_Jumps_Standard.pdf',
    );
    expect(
      ResearchExportService.exportFileName(
        title: 'Quantum Entanglement',
        style: ResearchPdfStyle.standard,
      ),
      'Quantum_Entanglement_Standard.pdf',
    );
    expect(
      ResearchExportService.exportFileName(
        title: 'Quantum Entanglement',
        word: true,
      ),
      'Quantum_Entanglement.doc',
    );
  });

  test('markdown, LaTeX and HTML never reach the name, stop words and the eight '
      'word cap keep it a topic', () {
    expect(
      ResearchExportService.significantWords(
        '## The **Role** of <em>Solar</em> Irradiance in '
        r'$E = mc^2$ Microgrid Load [balancing](https://example.org/a/b)',
      ),
      ['Role', 'Solar', 'Irradiance', 'Microgrid', 'Load', 'Balancing'],
    );

    final twelve = ResearchExportService.exportFileName(
      title: 'Alpha Beta Gamma Delta Epsilon Zeta Eta Theta Iota Kappa Lambda Mu',
      style: ResearchPdfStyle.standard,
    );
    expect(
      twelve,
      'Alpha_Beta_Gamma_Delta_Epsilon_Zeta_Eta_Theta_Standard.pdf',
    );
    expect(ResearchExportService.significantWords(twelve), hasLength(8));

    // A Latin word keeps the shape that carries meaning; the rest is Title_Case.
    expect(
      ResearchExportService.significantWords('MCMC sampling with PyMC in GDP data'),
      ['MCMC', 'Sampling', 'PyMC', 'GDP', 'Data'],
    );

    // Illegals of Android/Windows never survive, separators collapse.
    final unsafe = ResearchExportService.exportFileName(
      title: 'Solar / Wind :  "Load" <b>Forecast</b> | Grid ? Power * Energy',
      style: ResearchPdfStyle.standard,
    );
    expect(RegExp(r'[<>:"/\\|?*]').hasMatch(unsafe), isFalse);
    expect(unsafe, isNot(contains('__')));
    expect(
      unsafe,
      'Solar_Wind_Load_Forecast_Grid_Power_Energy_Standard.pdf',
    );
  });

  test('the cap keeps whole words, a single-word topic names the domain and a '
      'collision gets the minute stamp', () {
    final long = List.filled(20, 'Tensor').join(' ');
    final slug = ResearchExportService.topicSlug(long);
    expect(slug.length, lessThanOrEqualTo(ResearchExportService.maxFileNameSlug));
    expect(slug, isNot(endsWith('_')));
    expect(slug, isNot(contains('__')));
    // Whole words only: the tail is never a cut in the middle of one.
    for (final word in slug.split('_')) {
      expect(word, 'Tensor');
    }

    final arabic = List.filled(20, 'السلاسل').join(' ');
    final arabicSlug = ResearchExportService.topicSlug(arabic);
    expect(
      arabicSlug.length,
      lessThanOrEqualTo(ResearchExportService.maxFileNameSlug),
    );
    for (final word in arabicSlug.split('_')) {
      expect(word, 'السلاسل');
    }

    // Fewer than two usable words: the discipline and the year name the report.
    final year = DateTime(2027, 1, 2, 11, 3);
    expect(
      ResearchExportService.exportFileName(
        title: 'Microgrid',
        style: ResearchPdfStyle.standard,
        now: year,
      ),
      'Energy_2027_Standard.pdf',
    );
    expect(
      ResearchExportService.exportFileName(
        title: 'Microgrid',
        style: ResearchPdfStyle.luxury,
        now: year,
        word: true,
      ),
      'Energy_2027.doc',
    );

    // A fresh export never carries a numeric suffix; only a real collision
    // adds `_<yyyyMMdd_HHmm>`.
    const name = 'Quantum_Entanglement_Standard.pdf';
    expect(
      ResearchExportService.exportFileName(
        title: 'Quantum Entanglement',
        style: ResearchPdfStyle.standard,
        now: year,
        exists: (candidate) => candidate == name,
      ),
      'Quantum_Entanglement_20270102_1103_Standard.pdf',
    );
    expect(
      ResearchExportService.exportFileName(
        title: 'Quantum Entanglement',
        style: ResearchPdfStyle.standard,
        now: year,
        exists: (candidate) => candidate.contains('_1.'),
      ),
      name,
      reason: 'a fresh export is never numbered',
    );
    // The placeholder of the audited report is unreachable while the topic has
    // a usable word.
    expect(
      ResearchExportService.exportFileName(
        title: 'Short-horizon microgrid load forecasting',
        style: ResearchPdfStyle.luxury,
        now: year,
      ),
      'Short_Horizon_Microgrid_Load_Forecasting_Luxury.pdf',
    );
  });
}
