const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const source = fs.readFileSync('app.js', 'utf8');
const calibrationSource = fs.readFileSync('calibration.js', 'utf8');

function setup(storage = new Map()) {
  const elements = new Map();
  let now = 0;
  const paint = { setTransform() {}, fillRect() {}, beginPath() {}, moveTo() {}, lineTo() {}, stroke() {} };
  const createElement = id => ({
    id, value: '', textContent: '', innerHTML: '', hidden: ['resultData', 'arenaFinish', 'target', 'crosshair', 'playHud'].includes(id),
    disabled: false, style: { setProperty() {} }, listeners: {}, children: {},
    classList: { toggle() {} }, dataset: {},
    addEventListener(name, handler) { this.listeners[name] = handler; },
    setAttribute() {}, querySelector(selector) { return this.children[selector] ||= createElement('child'); },
    getContext() { return paint; }, scrollIntoView() {}, clientWidth: 800, clientHeight: 410,
    selectedOptions: [{ textContent: '30–45 cm' }]
  });
  const get = id => { if (!elements.has(id)) elements.set(id, createElement(id)); return elements.get(id); };
  get('dpi').value = '800';
  get('currentSens').value = '0.350';
  get('pad').value = 'medium';
  get('style').value = 'hybrid';
  const tabs = ['grid', 'micro', 'track'].map(key => ({ ...createElement(key), dataset: { test: key } }));
  const roles = ['balanced', 'precision', 'dynamic'].map(key => ({ ...createElement(key), dataset: { role: key } }));
  const document = {
    listeners: {}, pointerLockElement: null, fullscreenElement: null,
    getElementById: get, querySelectorAll(selector) { return selector === '[data-test]' ? tabs : roles; },
    addEventListener(name, handler) { this.listeners[name] = handler; },
    exitPointerLock() { this.pointerLockElement = null; },
    exitFullscreen() { this.fullscreenElement = null; }
  };
  get('arena').requestFullscreen = async () => { document.fullscreenElement = get('arena'); };
  get('arena').requestPointerLock = () => { document.pointerLockElement = get('arena'); };
  const context = vm.createContext({
    document, window: { addEventListener() {}, devicePixelRatio: 1 }, navigator: {},
    localStorage: { getItem(key) { return storage.get(key) ?? null; }, setItem(key, value) { storage.set(key, value); } },
    performance: { now: () => now }, requestAnimationFrame: () => 1, cancelAnimationFrame() {}, console
  });
  const run = code => vm.runInContext(code, context);
  run(calibrationSource);
  run(source);
  return { get, document, storage, run, advance(ms) { now += ms; }, snapshot() { return JSON.parse(run('JSON.stringify(rounds)')); } };
}

async function begin(app, mode = 'grid') {
  app.run(`setMode('${mode}')`);
  await app.run('startTest()');
  app.document.listeners.pointerlockchange();
}

async function complete(app, mode, directional = {}) {
  await begin(app, mode);
  if (mode === 'track') {
    app.run('stats.activeMs = 16000; stats.coveredMs = 12000');
  } else {
    const stats = { hits: 20, attempts: 25, firstShots: 25, reactionTotal: 10000, overshoots: 0, undershoots: 0, ...directional };
    app.run(`Object.assign(stats, ${JSON.stringify(stats)})`);
  }
  app.advance(mode === 'track' ? 20000 : 30000);
  app.run('tick(performance.now())');
}

test('game aiming, misses, countdown and pointer lock still work', async () => {
  const app = setup();
  await begin(app);
  assert.equal(app.document.fullscreenElement, app.get('arena'));
  assert.equal(app.document.pointerLockElement, app.get('arena'));
  const before = app.get('target').style.left;
  app.document.listeners.mousemove({ movementX: 20, movementY: 0 });
  assert.notEqual(app.get('target').style.left, before);
  assert.equal(app.get('crosshair').style.left, undefined);
  app.advance(1000);
  app.run('tick(performance.now())');
  assert.equal(app.get('hudTimer').textContent, '29.0');
  app.run('cameraYaw = targetYaw + 5; cameraPitch = targetPitch');
  app.get('arena').listeners.pointerdown({ button: 0 });
  assert.equal(app.run('stats.hits'), 0);
  for (let i = 0; i < 5; i++) {
    app.advance(500);
    app.run('cameraYaw = targetYaw; cameraPitch = targetPitch');
    app.get('arena').listeners.pointerdown({ button: 0 });
  }
  app.advance(30000);
  app.run('tick(performance.now())');
  assert.equal(app.get('timerText').textContent, '0.0');
  assert.equal(app.document.fullscreenElement, null);
  assert.equal(app.snapshot()[0].results.grid.hits, 5);
});

test('all three scores survive switching, generation, a new round and reload', async () => {
  const app = setup();
  await complete(app, 'grid');
  await complete(app, 'micro');
  await complete(app, 'track');
  const firstRound = app.snapshot()[0];
  assert.deepEqual(Object.keys(firstRound.results), ['grid', 'micro', 'track']);
  app.run("setMode('micro')");
  assert.equal(app.get('primaryValue').textContent, 20);
  assert.match(app.get('finishDetail').textContent, /准确率 80%/);
  assert.equal(app.get('currentSens').value, '0.350');
  assert.equal(app.get('resultData').hidden, true);
  app.run('generate()');
  assert.match(app.get('confidenceTag').textContent, /^3 项测试/);
  assert.deepEqual(app.snapshot()[0].results, firstRound.results);
  const proposed = app.get('currentSens').value;
  app.run('generate()');
  assert.equal(app.get('currentSens').value, proposed);
  await complete(app, 'micro');
  await complete(app, 'grid');
  await complete(app, 'track');
  assert.equal(app.snapshot().length, 2);
  assert.equal(app.snapshot()[1].recommendation, undefined, 'finishing a test must not auto-generate');
  assert.deepEqual(Object.keys(app.snapshot()[1].results), ['micro', 'grid', 'track']);
  assert.deepEqual(app.snapshot()[0].results, firstRound.results);
  const reloaded = setup(app.storage);
  assert.deepEqual(reloaded.snapshot(), app.snapshot());
  assert.equal(reloaded.get('gridState').textContent, '已完成');
  assert.match(reloaded.get('roundRecords').innerHTML, /第 1 轮/);
  assert.match(reloaded.get('roundRecords').innerHTML, /第 2 轮/);
});

test('neutral rounds explore both sides, then settle without endless upward drift', async () => {
  const app = setup();
  app.get('currentSens').value = '0.100';
  const proposed = [];
  for (let i = 0; i < 5; i++) {
    await complete(app, 'grid', { hits: 60, attempts: 60, firstShots: 60, reactionTotal: 15000 });
    app.run('generate()');
    proposed.push(Number(app.get('currentSens').value));
    app.run('generate()');
    assert.equal(Number(app.get('currentSens').value), proposed.at(-1));
  }
  assert.ok(proposed[0] < .1);
  assert.ok(proposed[1] > .1);
  assert.deepEqual(proposed.slice(2), [.1, .1, .1]);
  assert.equal(app.snapshot().length, 5);
});

test('directional evidence can lower or raise sensitivity and flows into next test', async () => {
  for (const [counts, direction] of [[{ overshoots: 8, undershoots: 1 }, -1], [{ overshoots: 1, undershoots: 8 }, 1]]) {
    const app = setup();
    await complete(app, 'grid', counts);
    app.run('generate()');
    const next = Number(app.get('currentSens').value);
    assert.equal(Math.sign(next - .35), direction);
    assert.ok(Math.abs(next - .35) <= .35 * .06 + 1e-9);
    const reloaded = setup(app.storage);
    assert.equal(Number(reloaded.get('currentSens').value), next);
    const before = reloaded.snapshot();
    reloaded.run('generate()');
    assert.deepEqual(reloaded.snapshot(), before);
    await begin(reloaded);
    assert.equal(reloaded.run('testSensitivity'), next);
    assert.equal(reloaded.run('degreesPerPixel()'), next * .07);
    assert.equal(reloaded.snapshot().length, 2);
  }
});

test('first-shot evidence distinguishes overshoot, undershoot and off-axis misses', async () => {
  const app = setup();
  await begin(app);
  for (const [x, y, expectedOver, expectedUnder] of [[16, 0, 1, 0], [8, 0, 1, 1], [16, 10, 1, 1]]) {
    app.run(`aimOriginYaw = 0; aimOriginPitch = 0; targetYaw = 12; targetPitch = 0; cameraYaw = ${x}; cameraPitch = ${y}; firstShotRecorded = false`);
    app.get('arena').listeners.pointerdown({ button: 0 });
    app.get('arena').listeners.pointerdown({ button: 0 });
    assert.equal(app.run('stats.overshoots'), expectedOver);
    assert.equal(app.run('stats.undershoots'), expectedUnder);
  }
  assert.equal(app.run('stats.firstShots'), 3);
});

test('editing the baseline or DPI and cancelling a retest does not erase saved scores', async () => {
  const app = setup();
  await complete(app, 'grid');
  const original = app.snapshot()[0].results;
  await begin(app, 'grid');
  app.document.pointerLockElement = null;
  app.document.listeners.pointerlockchange();
  assert.deepEqual(app.snapshot()[0].results, original);
  app.get('currentSens').value = '0.420';
  app.get('currentSens').listeners.change();
  assert.deepEqual(app.snapshot()[0].results, original);
  app.get('dpi').value = '1600';
  await complete(app, 'micro');
  assert.equal(app.snapshot()[1].dpi, 1600);
  assert.equal(app.snapshot()[1].sensitivity, .42);
  assert.deepEqual(app.snapshot()[0].results, original);
  assert.equal(app.get('generateButton').disabled, true, 'scores from different baselines must not be mixed');
});

test('a successful corrected shot still records the preceding overshoot', async () => {
  const app = setup();
  await begin(app);
  const distance = app.run('aimTrace.distance');
  for (const progress of [.7, 1.2, 1]) {
    app.run(`cameraYaw = aimOriginYaw + aimTrace.ux * aimTrace.distance * ${progress}; cameraPitch = aimOriginPitch + aimTrace.uy * aimTrace.distance * ${progress}`);
    const delta = progress === .7 ? .7 : progress === 1.2 ? .5 : -.2;
    app.run(`recordAimMovement(aimTrace.ux * ${distance * delta}, aimTrace.uy * ${distance * delta}, performance.now())`);
  }
  app.get('arena').listeners.pointerdown({ button: 0 });
  assert.equal(app.run('stats.hits'), 1);
  assert.equal(app.run('stats.overshoots'), 0);
  assert.equal(app.run('stats.trajectorySamples'), 1);
  assert.ok(app.run('stats.biasSum') > .19);
});

test('older frozen recommendations can be recalibrated without deleting their scores', () => {
  const storage = new Map([['valorant-sens-rounds-v3', JSON.stringify([{ id: 1, sensitivity: .35, dpi: 800,
    results: { grid: { sensitivity: .35, hits: 20, attempts: 25, firstShots: 20, accuracy: 80, reaction: 500 } },
    recommendation: { sensitivity: .35, base: .35, dpi: 800, reason: '样本不足', count: 1 } }])]]);
  const app = setup(storage);
  assert.equal(app.get('generateButton').disabled, false);
  app.run('generate()');
  assert.notEqual(app.get('currentSens').value, '0.350');
  assert.equal(app.snapshot()[0].results.grid.hits, 20);
  assert.equal(app.snapshot()[0].recommendation.version, 4);
  assert.equal(app.snapshot()[0].legacyRecommendation.sensitivity, .35);
});

test('the delivered page supplies every referenced UI element and loads the engine first', () => {
  const html = fs.readFileSync('index.html', 'utf8');
  for (const match of source.matchAll(/\$\('([^']+)'\)/g)) {
    assert.ok(html.includes(`id="${match[1]}"`), `Missing page element: ${match[1]}`);
  }
  assert.ok(html.indexOf('src="calibration.js"') < html.indexOf('src="app.js"'));
});
