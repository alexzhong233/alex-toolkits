const test = require('node:test');
const assert = require('node:assert/strict');
const Calibration = require('./calibration.js');

const clicks = (overrides = {}) => ({ sensitivity: .35, hits: 30, attempts: 35, accuracy: 86, reaction: 600,
  firstShots: 35, trajectorySamples: 12, biasSum: 0, pathDistance: 140, targetDistance: 120, ...overrides });
const round = (id, sensitivity, results = { grid: clicks() }) => ({ id, calibrationId: 1, anchor: .35, dpi: 800, sensitivity, results });

test('complete trajectories adjust sensitivity even when the first click hits', () => {
  const over = round(1, .35, { grid: clicks({ hits: 30, attempts: 30, accuracy: 100, overshoots: 0, biasSum: 1.2 }) });
  const under = round(1, .35, { grid: clicks({ hits: 30, attempts: 30, accuracy: 100, undershoots: 0, biasSum: -1.2 }) });
  assert.ok(Calibration.recommend(over, [over]).sensitivity < .35);
  assert.ok(Calibration.recommend(under, [under]).sensitivity > .35);
  assert.equal(Calibration.recommend(over, [over]).status, '轨迹微调');
});

test('tracking lag and leading errors influence direction, not just accuracy', () => {
  for (const [bias, direction] of [[-8000, 1], [8000, -1]]) {
    const current = round(1, .35, { grid: clicks({ trajectorySamples: 0 }),
      track: { sensitivity: .35, active: 18, covered: 12, accuracy: 67, trackBiasMs: 8000, trackBiasIntegral: bias } });
    const rec = Calibration.recommend(current, [current]);
    assert.equal(rec.status, '轨迹微调');
    assert.equal(Math.sign(rec.sensitivity - .35), direction);
  }
});

test('unclear directions produce bounded lower and upper trials followed by convergence', () => {
  const baseline = round(1, .35);
  const first = Calibration.recommend(baseline, [baseline]);
  assert.equal(first.status, '对比候选');
  assert.ok(first.sensitivity < .35);
  const lower = round(2, first.sensitivity);
  const second = Calibration.recommend(lower, [baseline, lower]);
  assert.equal(second.status, '对比候选');
  assert.ok(second.sensitivity > .35);
  const upper = round(3, second.sensitivity);
  const third = Calibration.recommend(upper, [baseline, lower, upper]);
  assert.equal(third.sensitivity, .35);
  const final = round(4, third.sensitivity);
  assert.equal(Calibration.recommend(final, [baseline, lower, upper, final]).status, '暂时收敛');
});

test('precision and throughput select a tested better candidate', () => {
  const baseline = round(1, .35);
  const lower = round(2, .341, { grid: clicks({ hits: 36, attempts: 38, accuracy: 95 }) });
  const upper = round(3, .359);
  const rec = Calibration.recommend(upper, [baseline, lower, upper]);
  assert.equal(rec.sensitivity, .341);
  assert.match(rec.reason, /下降|综合表现/);
});

test('worsening an adjustment rolls back to a previously tested better sensitivity', () => {
  const baseline = round(1, .35);
  const poor = round(2, .341, { grid: clicks({ hits: 20, attempts: 35, accuracy: 57, biasSum: 1.2 }) });
  const rec = Calibration.recommend(poor, [baseline, poor]);
  assert.equal(rec.status, '回退验证');
  assert.equal(rec.sensitivity, .35);
});

test('samples from another calibration or DPI cannot choose a candidate', () => {
  const current = round(1, .35);
  const unrelated = { ...round(2, .341, { grid: clicks({ hits: 100, attempts: 100, accuracy: 100 }) }), calibrationId: 2 };
  assert.deepEqual(Calibration.recommend(current, [current, unrelated]), Calibration.recommend(current, [current]));
  const otherDpi = { ...unrelated, calibrationId: 1, dpi: 1600 };
  assert.deepEqual(Calibration.recommend(current, [current, otherDpi]), Calibration.recommend(current, [current]));
});

test('large directional signals stay within per-round and session bounds', () => {
  for (const base of [.05, .1, .35, 1.5]) {
    for (const biasSum of [-20, 20]) {
      const current = { ...round(1, base, { grid: clicks({ biasSum }) }), anchor: base };
      const rec = Calibration.recommend(current, [current]);
      assert.ok(rec.sensitivity >= .05 && rec.sensitivity <= 1.5);
      assert.ok(Math.abs(rec.sensitivity / base - 1) <= .060001);
      assert.equal(Number(rec.sensitivity.toFixed(3)), rec.sensitivity);
    }
  }
});
