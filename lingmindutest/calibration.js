/* Shared recommendation logic. Browser input/graphics are deliberately outside this module. */
(function (root) {
  'use strict';
  const VERSION = 4;
  const clamp = (value, low, high) => Math.min(high, Math.max(low, value));
  const numeric = value => Number.isFinite(value) ? value : 0;
  const quantize = value => clamp(Math.round(value * 1000) / 1000, .05, 1.5);
  const same = (a, b) => Math.abs(a - b) < .0005;

  function performance(result, mode) {
    if (!result) return null;
    if (mode === 'track') {
      if (result.active < 5) return null;
      return Math.max(.001, numeric(result.covered) / result.active);
    }
    if (result.hits < 5 || result.attempts < 5) return null;
    const precision = clamp(result.accuracy / 100, 0, 1);
    const efficiency = result.pathDistance > 0 && result.targetDistance > 0
      ? clamp(result.targetDistance / result.pathDistance, .3, 1) : 1;
    return result.hits / 30 * precision ** 2 * (.8 + .2 * efficiency);
  }

  function compare(candidate, reference) {
    let total = 0;
    let weights = 0;
    const modes = [];
    for (const [mode, weight] of [['grid', 1], ['micro', 1.3], ['track', .8]]) {
      const a = performance(candidate.results[mode], mode);
      const b = performance(reference.results[mode], mode);
      if (a === null || b === null) continue;
      total += clamp(Math.log(a / b), -1, 1) * weight;
      weights += weight;
      modes.push(mode);
    }
    return weights ? { ratio: Math.exp(total / weights), modes } : null;
  }

  function analyze(round) {
    const evidence = [];
    let weightedStep = 0;
    let totalWeight = 0;
    for (const mode of ['grid', 'micro']) {
      const result = round.results[mode];
      if (!result) continue;
      const samples = numeric(result.trajectorySamples);
      const meanBias = samples ? numeric(result.biasSum) / samples : 0;
      let step = 0;
      let quality = 0;
      if (samples >= 4) {
        step = clamp(-meanBias * .6, -.06, .06);
        quality = clamp(samples / 12, .35, 1);
      } else {
        const over = numeric(result.overshoots);
        const under = numeric(result.undershoots);
        const count = over + under;
        if (count >= 3 && numeric(result.firstShots) >= 5) {
          step = clamp((under - over) / count * .04, -.04, .04);
          quality = .35;
        }
      }
      if (quality) {
        const weight = quality * (mode === 'micro' ? 1.3 : 1);
        weightedStep += step * weight;
        totalWeight += weight;
      }
      const label = mode === 'grid' ? '点击瞄准' : '微目标精度';
      const efficiency = result.pathDistance > 0 ? clamp(result.targetDistance / result.pathDistance, 0, 1) : null;
      evidence.push({ mode, label, samples, bias: meanBias, accuracy: result.accuracy,
        detail: samples >= 4
          ? `${samples} 条完整轨迹 · 初次落点${meanBias > .015 ? '过冲' : meanBias < -.015 ? '偏短' : '接近目标'}${Math.abs(meanBias) > .015 ? '约 ' + (Math.abs(meanBias) * 100).toFixed(1) + '%' : ''}${efficiency !== null ? ' · 路径效率 ' + Math.round(efficiency * 100) + '%' : ''}`
          : `${result.hits} 次命中 · ${result.accuracy}% 准确率 · 轨迹样本不足，参与候选比较` });
    }
    const tracking = round.results.track;
    if (tracking) {
      const ms = numeric(tracking.trackBiasMs);
      const bias = ms ? numeric(tracking.trackBiasIntegral) / ms : 0;
      if (ms >= 3000 && tracking.active >= 5) {
        const weight = .6 * clamp(ms / 10000, .4, 1);
        weightedStep += clamp(-bias * .025, -.05, .05) * weight;
        totalWeight += weight;
      }
      evidence.push({ mode: 'track', label: '动态跟枪', samples: Math.round(ms / 1000), bias, accuracy: tracking.accuracy,
        detail: `${tracking.accuracy}% 覆盖率 · ${ms >= 3000 ? bias < -.15 ? '准星持续落后于目标' : bias > .15 ? '准星经常超前于目标' : '跟随偏差接近均衡' : '跟随方向样本不足'}` });
    }
    return { step: totalWeight ? weightedStep / totalWeight : 0, evidence, sampleWeight: totalWeight };
  }

  function recommend(round, history, profile = {}) {
    const analysis = analyze(round);
    const anchor = quantize(round.anchor || round.sensitivity);
    const session = history.filter(item => (item.calibrationId || item.id) === (round.calibrationId || round.id) && item.dpi === round.dpi);
    const baseline = session.find(item => same(item.sensitivity, anchor) && performance(item.results.grid, 'grid') !== null) || round;
    const comparable = session.filter(item => performance(item.results.grid, 'grid') !== null);
    const comparison = compare(round, baseline);
    const ranked = comparable.map(item => ({ round: item, comparison: compare(item, baseline) })).filter(item => item.comparison)
      .sort((a, b) => b.comparison.ratio - a.comparison.ratio);
    const best = ranked[0]?.round || baseline;
    let sensitivity;
    let status;
    let reason;

    // A tested adjustment that substantially worsens performance should be reversed.
    const bestComparison = compare(round, best);
    if (session.length > 1 && !same(round.sensitivity, best.sensitivity) && bestComparison && bestComparison.ratio < .92) {
      sensitivity = best.sensitivity;
      status = '回退验证';
      reason = `本轮与已测较好值相比，综合表现下降约 ${Math.round((1 - bestComparison.ratio) * 100)}%。先回到 ${best.sensitivity.toFixed(3)} 复测，避免沿着效果较差的方向继续调整。`;
    } else if (analysis.sampleWeight > 0 && Math.abs(analysis.step) >= .006) {
      const maxStep = profile.role === 'precision' || profile.style === 'arm' ? .04 : .06;
      const step = clamp(analysis.step, -maxStep, maxStep);
      sensitivity = quantize(clamp(round.sensitivity * (1 + step), anchor * .85, anchor * 1.15));
      status = '轨迹微调';
      reason = step < 0
        ? '完整瞄准轨迹或跟枪显示过冲／超前倾向，降低灵敏度后复测精度。'
        : '完整瞄准轨迹或跟枪显示落点偏短／跟随滞后倾向，提高灵敏度后复测速度与控制。';
    } else {
      const lower = quantize(anchor * .975);
      const upper = quantize(anchor * 1.025);
      const upperFirst = profile.role === 'dynamic' && profile.pad === 'small';
      const candidates = (upperFirst ? [upper, lower] : [lower, upper])
        .filter(value => !same(value, anchor));
      const untested = candidates.find(value => !comparable.some(item => same(item.sensitivity, value)));
      if (untested !== undefined) {
        sensitivity = untested;
        status = '对比候选';
        reason = `本轮没有明显的单向偏差，先试 ${sensitivity < anchor ? '略低' : '略高'}于起点的候选 ${sensitivity.toFixed(3)}。这是用于比较的试用值；下一轮完成相同测试后，再依据表现选优。`;
      } else {
        const bestGain = ranked[0]?.comparison.ratio || 1;
        sensitivity = bestGain >= 1.03 ? best.sensitivity : anchor;
        status = same(sensitivity, round.sensitivity) ? '暂时收敛' : '对比选优';
        reason = bestGain >= 1.03
          ? `已比较起点与上下候选，${best.sensitivity.toFixed(3)} 的综合表现比起点高约 ${Math.round((bestGain - 1) * 100)}%，优先使用该值。`
          : `已比较起点与上下候选，差异不足 3%，优先保留起点 ${anchor.toFixed(3)}。当前值相同是因为这次比较未找到明确优势。`;
      }
    }
    const min = Math.max(.05, Math.ceil((round.sensitivity * .94 - 1e-9) * 1000) / 1000);
    const max = Math.min(1.5, Math.floor((round.sensitivity * 1.06 + 1e-9) * 1000) / 1000);
    sensitivity = quantize(clamp(sensitivity, min, max));
    if (same(sensitivity, round.sensitivity) && status === '轨迹微调') {
      status = '精度限制';
      reason = '建议变化小于三位小数的最小步进，或已到本次校准的探索边界，保留当前值并继续复测。';
    }
    return { version: VERSION, sensitivity, base: round.sensitivity, dpi: round.dpi,
      count: Object.keys(round.results).length, status, reason, anchor,
      deltaPct: (sensitivity / round.sensitivity - 1) * 100,
      confidence: Object.keys(round.results).length >= 3 && analysis.sampleWeight >= 1.5 ? '较充分' : '需复测',
      evidence: analysis.evidence, comparison: comparison ? { deltaPct: (comparison.ratio - 1) * 100, modes: comparison.modes } : null };
  }

  const api = { VERSION, analyze, compare, performance, recommend };
  root.SensCalibration = api;
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
})(globalThis);
