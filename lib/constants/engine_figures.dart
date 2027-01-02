/// The three publication figures of Engine 4, in caption order.
///
/// Single source of truth: the Python runner, the PDF exporter and the
/// experiments engine all read these names from here.
abstract final class EngineFigures {
  static const forecastUncertainty = 'fig_1_forecast_uncertainty.png';
  static const baselineAblation = 'fig_2_baseline_ablation_bench.png';
  static const calibrationResiduals = 'fig_3_calibration_residuals.png';
  static const publication = [
    forecastUncertainty,
    baselineAblation,
    calibrationResiduals,
  ];
}
