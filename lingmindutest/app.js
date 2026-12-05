const MODES = {
  grid: { duration: 30, title: 'Aimlabs 式点击测试', label: 'GRID CLICK / 30 SEC', instruction: '转动视角，依次击中目标', hint: '准星固定中心；目标进入准星后左键射击。', description: '大目标随机出现，测量你的点击速度与初步控制能力。' },
  micro: { duration: 30, title: '微目标精度测试', label: 'MICRO PRECISION / 30 SEC', instruction: '转动视角，精确击中小目标', hint: '小目标随机出现；注意避免急停后的过度修正。', description: '小目标能反映你的微调精度和误点频率。' },
  track: { duration: 20, title: '动态跟枪测试', label: 'TRACKING / 20 SEC', instruction: '按住左键，持续跟随移动目标', hint: '准星固定中心；按住左键跟随目标。', description: '目标持续移动，测量稳定跟随的覆盖率。' }
};

const $ = id => document.getElementById(id);
const arena = $('arena');
const scene = $('rangeScene');
const sceneContext = scene.getContext('2d');
const Calibration = globalThis.SensCalibration;
let mode = 'grid';
let running = false;
let launching = false;
let frame = 0;
let deadline = 0;
let lastFrameTime = 0;
let targetBorn = 0;
let cameraYaw = 0;
let cameraPitch = 0;
let targetYaw = 0;
let targetPitch = 0;
let trackAnchorYaw = 0;
let trackAnchorPitch = 0;
let testSensitivity = .35;
let testDpi = 800;
let aimOriginYaw = 0;
let aimOriginPitch = 0;
let firstShotRecorded = false;
let aimTrace = null;
let targetSerial = 0;
let lastTargetYaw = 0;
let lastTargetPitch = 0;
let pressed = false;
let stats = emptyStats();
let rounds = readRounds();
let activeRound = rounds.at(-1) || null;
let results = activeRound?.results || {};
let selectedRole = 'balanced';

function emptyStats() { return { hits: 0, attempts: 0, reactionTotal: 0, coveredMs: 0, activeMs: 0, firstShots: 0, overshoots: 0, undershoots: 0,
  trajectorySamples: 0, biasSum: 0, pathDistance: 0, targetDistance: 0, corrections: 0, trackBiasIntegral: 0, trackBiasMs: 0 }; }
function validResults(saved) {
  if (!saved || typeof saved !== 'object') return {};
  return Object.fromEntries(Object.entries(saved).filter(([key, value]) => MODES[key] && value && Number.isFinite(value.accuracy) && Number.isFinite(value.sensitivity)));
}
function readRounds() {
  try {
    const saved = localStorage.getItem('valorant-sens-rounds-v3');
    if (saved !== null) {
      const parsed = JSON.parse(saved);
      if (!Array.isArray(parsed)) return [];
      return parsed.filter(round => round && Number.isInteger(round.id) && Number.isFinite(round.sensitivity) && round.sensitivity >= .05 && round.sensitivity <= 1.5 && Number.isInteger(round.dpi) && round.dpi >= 400 && round.dpi <= 3200)
        .map(round => {
          const savedResults = validResults(round.results);
          const recommendation = round.recommendation;
          return { id: round.id, sensitivity: round.sensitivity, dpi: round.dpi, results: savedResults,
            calibrationId: Number.isInteger(round.calibrationId) ? round.calibrationId : round.id,
            anchor: Number.isFinite(round.anchor) ? round.anchor : round.sensitivity,
            legacyRecommendation: recommendation?.version !== Calibration.VERSION ? recommendation || round.legacyRecommendation : round.legacyRecommendation,
            recommendation: recommendation?.version === Calibration.VERSION && Number.isFinite(recommendation.sensitivity) && recommendation.sensitivity >= .05 && recommendation.sensitivity <= 1.5
              ? { ...recommendation, base: round.sensitivity, dpi: round.dpi, count: Object.keys(savedResults).length }
              : undefined };
        });
    }
    // Keep any surviving scores from the earlier version. They have no directional measurements.
    const legacy = validResults(JSON.parse(localStorage.getItem('valorant-sens-tests-v2') || '{}'));
    const migrated = [];
    for (const [key, result] of Object.entries(legacy)) {
      let round = migrated.find(item => item.sensitivity === result.sensitivity);
      if (!round) {
        round = { id: migrated.length + 1, sensitivity: result.sensitivity, dpi: 800, results: {} };
        migrated.push(round);
      }
      round.results[key] = result;
    }
    return migrated;
  } catch { return []; }
}
function saveResults() { try { localStorage.setItem('valorant-sens-rounds-v3', JSON.stringify(rounds)); } catch {} }
function saveCurrentSensitivity(value) { try { localStorage.setItem('valorant-current-sens', value); } catch {} }
function ensureRound() {
  if (!activeRound || activeRound.recommendation || activeRound.sensitivity !== testSensitivity || activeRound.dpi !== testDpi) {
    const id = (rounds.at(-1)?.id || 0) + 1;
    const continues = activeRound?.recommendation && Math.abs(activeRound.recommendation.sensitivity - testSensitivity) < .0005 && activeRound.dpi === testDpi;
    activeRound = { id, sensitivity: testSensitivity, dpi: testDpi, results: {},
      calibrationId: continues ? activeRound.calibrationId || activeRound.id : id,
      anchor: continues ? activeRound.anchor || activeRound.sensitivity : testSensitivity };
    rounds.push(activeRound);
  }
  activeRound.calibrationId ||= activeRound.id;
  activeRound.anchor ||= activeRound.sensitivity;
  results = activeRound.results;
  saveResults();
  updateCompletion();
}
function clamp(value, min, max) { return Math.min(max, Math.max(min, value)); }
function setMode(next) {
  if (running) {
    running = false;
    pressed = false;
    cancelAnimationFrame(frame);
    releaseCapture();
  }
  mode = next;
  const config = MODES[mode];
  document.querySelectorAll('[data-test]').forEach(button => {
    const active = button.dataset.test === mode;
    button.classList.toggle('active', active);
    button.setAttribute('aria-selected', String(active));
  });
  $('modeLabel').textContent = config.label;
  $('modeTitle').textContent = config.title;
  $('arenaInstruction').textContent = `进入全屏，${config.instruction}`;
  $('modeHint').textContent = config.hint;
  $('hudMode').textContent = config.label.split(' / ')[0];
  $('testDescription').textContent = config.description;
  $('primaryLabel').textContent = mode === 'track' ? '有效跟随时间' : '命中目标';
  $('timerText').textContent = config.duration.toFixed(1);
  $('arenaStart').querySelector('small').textContent = `准星固定中心 · 鼠标控制视角 · ${config.duration} 秒`;
  $('arenaStart').hidden = false;
  $('arenaFinish').hidden = true;
  $('target').hidden = true;
  $('crosshair').hidden = true;
  $('playHud').hidden = true;
  stats = emptyStats();
  const saved = results[mode];
  if (saved) {
    stats = { ...emptyStats(), hits: saved.hits || 0, attempts: saved.attempts || 0,
      reactionTotal: (saved.reaction || 0) * (saved.hits || 0),
      coveredMs: (saved.covered || 0) * 1000, activeMs: (saved.active || 0) * 1000 };
    $('timerText').textContent = '0.0';
    $('arenaStart').hidden = true;
    $('arenaFinish').hidden = false;
    $('finishDetail').textContent = summarizeResult(mode, saved);
  }
  updateLive();
}
function degreesPerPixel() {
  return testSensitivity * .07;
}
function turnView(event) {
  if (!running || document.pointerLockElement !== arena) return;
  const beforeYaw = cameraYaw;
  const beforePitch = cameraPitch;
  cameraYaw += event.movementX * degreesPerPixel();
  cameraPitch = clamp(cameraPitch - event.movementY * degreesPerPixel(), -35, 35);
  recordAimMovement(cameraYaw - beforeYaw, cameraPitch - beforePitch, performance.now());
  renderScene();
}
function placeTarget(now) {
  // Repeat the same angular challenges for every sensitivity, so rounds can be compared.
  const index = targetSerial++;
  const angle = ((index * .61803398875 + .13) % 1) * Math.PI * 2;
  const distance = mode === 'micro' ? 6 + index % 4 * 1.8 : 10 + index % 5 * 2;
  targetYaw = cameraYaw + Math.cos(angle) * distance;
  targetPitch = clamp(cameraPitch + Math.sin(angle) * distance * .55, -25, 25);
  trackAnchorYaw = targetYaw;
  trackAnchorPitch = targetPitch;
  aimOriginYaw = cameraYaw;
  aimOriginPitch = cameraPitch;
  firstShotRecorded = false;
  const dx = targetYaw - cameraYaw;
  const dy = targetPitch - cameraPitch;
  const length = Math.hypot(dx, dy);
  aimTrace = { distance: length, ux: dx / length, uy: dy / length, progress: 0, peak: 0, path: 0,
    events: 0, endpoint: null, lastMove: now, lastDirection: 0, corrections: 0 };
  targetBorn = now;
  renderScene();
}
function targetRadius() { return mode === 'micro' ? .8 : mode === 'track' ? 1.5 : 1.8; }
function onTarget() { return Math.hypot(targetYaw - cameraYaw, targetPitch - cameraPitch) <= targetRadius(); }
function recordAimMovement(dx, dy, now) {
  if (mode === 'track' || !aimTrace || firstShotRecorded) return;
  const trace = aimTrace;
  const along = dx * trace.ux + dy * trace.uy;
  trace.path += Math.hypot(dx, dy);
  trace.events++;
  trace.progress = ((cameraYaw - aimOriginYaw) * trace.ux + (cameraPitch - aimOriginPitch) * trace.uy) / trace.distance;
  const direction = Math.abs(along) > .08 ? Math.sign(along) : 0;
  if (trace.events >= 3 && trace.peak > .55 && along < -Math.max(.15, trace.distance * .025) && trace.endpoint === null) trace.endpoint = trace.peak;
  if (direction && trace.lastDirection && direction !== trace.lastDirection && trace.peak > .55) trace.corrections++;
  if (direction) trace.lastDirection = direction;
  trace.peak = Math.max(trace.peak, trace.progress);
  trace.lastMove = now;
}
function recordAimTrajectory() {
  if (!aimTrace || aimTrace.distance < targetRadius() * 2 || aimTrace.events < 2) return;
  const trace = aimTrace;
  const sideError = Math.abs((cameraYaw - aimOriginYaw) * trace.uy - (cameraPitch - aimOriginPitch) * trace.ux);
  if (sideError > trace.distance * .45) return;
  let endpoint = trace.endpoint;
  if (endpoint === null) {
    endpoint = onTarget() && trace.peak <= 1 + targetRadius() / trace.distance ? 1 : trace.progress;
  }
  stats.trajectorySamples++;
  stats.biasSum += clamp(endpoint - 1, -.35, .35);
  stats.pathDistance += trace.path;
  stats.targetDistance += trace.distance;
  stats.corrections += trace.corrections;
}
function recordFirstShot() {
  if (firstShotRecorded) return;
  firstShotRecorded = true;
  stats.firstShots++;
  recordAimTrajectory();
  const dx = targetYaw - aimOriginYaw;
  const dy = targetPitch - aimOriginPitch;
  const distance = Math.hypot(dx, dy);
  if (distance < targetRadius() * 3 || onTarget()) return;
  const errorX = cameraYaw - targetYaw;
  const errorY = cameraPitch - targetPitch;
  const along = (errorX * dx + errorY * dy) / distance;
  const lateral = Math.abs(errorX * dy - errorY * dx) / distance;
  // Only a first shot close to the intended movement line provides directional evidence.
  if (lateral > targetRadius() * 1.5 || Math.abs(along) > distance * .75) return;
  if (along > targetRadius()) stats.overshoots++;
  else if (along < -targetRadius()) stats.undershoots++;
}
function renderScene() {
  const width = arena.clientWidth;
  const height = arena.clientHeight;
  if (!width || !height) return;
  const ratio = window.devicePixelRatio || 1;
  if (scene.width !== Math.round(width * ratio) || scene.height !== Math.round(height * ratio)) {
    scene.width = Math.round(width * ratio);
    scene.height = Math.round(height * ratio);
  }
  sceneContext.setTransform(ratio, 0, 0, ratio, 0, 0);
  const focal = width / (2 * Math.tan(103 * Math.PI / 360));
  const scale = focal * Math.PI / 180;
  const horizon = height * .52 + cameraPitch * scale;
  sceneContext.fillStyle = '#182823';
  sceneContext.fillRect(0, 0, width, height);
  sceneContext.fillStyle = '#243b32';
  sceneContext.fillRect(0, horizon, width, height - horizon);
  sceneContext.fillStyle = '#6a927c';
  sceneContext.fillRect(0, horizon - 2, width, 3);
  sceneContext.strokeStyle = '#456c57';
  sceneContext.lineWidth = 1;
  for (let i = 1; i <= 8; i++) {
    const y = horizon + (height - horizon) * (i / 8) ** 1.8;
    sceneContext.beginPath(); sceneContext.moveTo(0, y); sceneContext.lineTo(width, y); sceneContext.stroke();
  }
  for (let i = -8; i <= 8; i++) {
    const x = width / 2 + (i * 12 - cameraYaw % 12) * scale;
    sceneContext.beginPath(); sceneContext.moveTo(x, horizon); sceneContext.lineTo(width / 2 + (x - width / 2) * 2.2, height); sceneContext.stroke();
  }
  for (let i = -5; i <= 5; i++) {
    const x = width / 2 + (i * 22 - cameraYaw % 22) * scale;
    sceneContext.fillStyle = i % 2 ? '#294638' : '#31513f';
    sceneContext.fillRect(x - 1, horizon - height * .22, 2, height * .22);
    sceneContext.fillStyle = '#426b50';
    sceneContext.fillRect(x - 16, horizon - height * .22, 32, 3);
  }
  if (!running) return;
  const yaw = (targetYaw - cameraYaw) * Math.PI / 180;
  const pitch = (targetPitch - cameraPitch) * Math.PI / 180;
  if (Math.abs(yaw) >= Math.PI / 2 || Math.abs(pitch) >= Math.PI / 2) { $('target').hidden = true; return; }
  const x = width / 2 + Math.tan(yaw) * focal;
  const y = height / 2 - Math.tan(pitch) * focal / Math.cos(yaw);
  const diameter = Math.tan(targetRadius() * Math.PI / 180) * 2 * focal / Math.cos(yaw);
  $('target').style.left = `${x}px`;
  $('target').style.top = `${y}px`;
  $('target').style.setProperty('--target-size', `${diameter}px`);
  $('target').hidden = x < -diameter || x > width + diameter || y < -diameter || y > height + diameter;
}
function releaseCapture() {
  if (document.pointerLockElement === arena) document.exitPointerLock?.();
  if (document.fullscreenElement === arena) document.exitFullscreen?.();
}
function startFailed() {
  launching = false;
  releaseCapture();
  $('arenaStart').hidden = false;
  $('arenaStart').querySelector('small').textContent = '请使用支持全屏和鼠标锁定的桌面浏览器';
  $('startButton').disabled = false;
  $('retryButton').disabled = false;
}
async function startTest() {
  if (launching || running) return;
  const inputs = validateInputs();
  if (!inputs) return;
  if (!arena.requestFullscreen || !arena.requestPointerLock) { startFailed(); return; }
  testSensitivity = inputs.current;
  testDpi = inputs.dpi;
  saveCurrentSensitivity(testSensitivity.toFixed(3));
  try { localStorage.setItem('valorant-dpi', String(testDpi)); } catch {}
  launching = true;
  $('startButton').disabled = true;
  $('retryButton').disabled = true;
  try {
    const lock = arena.requestPointerLock();
    const full = arena.requestFullscreen();
    await Promise.all([lock, full]);
    beginTest();
  } catch { startFailed(); }
}
function beginTest() {
  if (!launching || document.pointerLockElement !== arena || document.fullscreenElement !== arena) return;
  launching = false;
  $('startButton').disabled = false;
  $('retryButton').disabled = false;
  const config = MODES[mode];
  ensureRound();
  stats = emptyStats();
  running = true;
  pressed = false;
  $('arenaStart').hidden = true;
  $('arenaFinish').hidden = true;
  $('target').hidden = false;
  $('crosshair').hidden = false;
  $('playHud').hidden = false;
  cameraYaw = 0;
  cameraPitch = 0;
  targetSerial = 0;
  const now = performance.now();
  deadline = now + config.duration * 1000;
  lastFrameTime = now;
  placeTarget(now);
  updateLive();
  cancelAnimationFrame(frame);
  frame = requestAnimationFrame(tick);
}
function tick(now) {
  if (!running) return;
  const remaining = Math.max(0, deadline - now);
  $('timerText').textContent = (remaining / 1000).toFixed(1);
  $('hudTimer').textContent = (remaining / 1000).toFixed(1);
  if (mode !== 'track' && aimTrace && !firstShotRecorded && aimTrace.endpoint === null && aimTrace.events >= 3 && aimTrace.path > aimTrace.distance * .5 && now - aimTrace.lastMove > 100) {
    aimTrace.endpoint = aimTrace.progress;
  }
  if (mode === 'track') {
    const dt = Math.min(100, Math.max(0, now - lastFrameTime));
    const elapsed = (MODES.track.duration * 1000 - remaining) / 1000;
    targetYaw = trackAnchorYaw + Math.sin(elapsed * 1.65) * 11;
    targetPitch = trackAnchorPitch + Math.sin(elapsed * 2.35 + .6) * 5;
    if (pressed) {
      stats.activeMs += dt;
      if (onTarget()) stats.coveredMs += dt;
      const vx = Math.cos(elapsed * 1.65) * 11 * 1.65;
      const vy = Math.cos(elapsed * 2.35 + .6) * 5 * 2.35;
      const speed = Math.hypot(vx, vy);
      if (elapsed > 1.5 && speed > 7) {
        const bias = ((cameraYaw - targetYaw) * vx + (cameraPitch - targetPitch) * vy) / speed / targetRadius();
        stats.trackBiasIntegral += clamp(bias, -2, 2) * dt;
        stats.trackBiasMs += dt;
      }
    }
    updateLive();
  }
  renderScene();
  lastFrameTime = now;
  if (remaining <= 0) endTest();
  else frame = requestAnimationFrame(tick);
}
function updateLive() {
  if (mode === 'track') {
    $('primaryValue').textContent = (stats.coveredMs / 1000).toFixed(1) + 's';
    $('hudScore').textContent = (stats.coveredMs / 1000).toFixed(1) + 's';
    $('accuracyValue').innerHTML = `${Math.round(stats.activeMs ? stats.coveredMs / stats.activeMs * 100 : 0)}<sup>%</sup>`;
    $('reactionValue').innerHTML = '—<sup>ms</sup>';
  } else {
    $('primaryValue').textContent = stats.hits;
    $('hudScore').textContent = stats.hits;
    $('accuracyValue').innerHTML = `${Math.round(stats.attempts ? stats.hits / stats.attempts * 100 : 0)}<sup>%</sup>`;
    $('reactionValue').innerHTML = stats.hits ? `${Math.round(stats.reactionTotal / stats.hits)}<sup>ms</sup>` : '—<sup>ms</sup>';
  }
}
function endTest() {
  if (!running) return;
  running = false;
  pressed = false;
  cancelAnimationFrame(frame);
  $('timerText').textContent = '0.0';
  $('target').hidden = true;
  $('crosshair').hidden = true;
  $('playHud').hidden = true;
  releaseCapture();
  let summary;
  if (mode === 'track') {
    const accuracy = Math.round(stats.activeMs ? stats.coveredMs / stats.activeMs * 100 : 0);
    results.track = { accuracy, covered: stats.coveredMs / 1000, active: stats.activeMs / 1000, sensitivity: testSensitivity,
      trackBiasIntegral: stats.trackBiasIntegral, trackBiasMs: stats.trackBiasMs };
    summary = `跟随覆盖率 ${accuracy}% · 有效跟随 ${(stats.coveredMs / 1000).toFixed(1)} 秒`;
  } else {
    const accuracy = Math.round(stats.attempts ? stats.hits / stats.attempts * 100 : 0);
    const reaction = stats.hits ? Math.round(stats.reactionTotal / stats.hits) : 0;
    results[mode] = { accuracy, hits: stats.hits, attempts: stats.attempts, reaction, sensitivity: testSensitivity,
      firstShots: stats.firstShots, overshoots: stats.overshoots, undershoots: stats.undershoots,
      trajectorySamples: stats.trajectorySamples, biasSum: stats.biasSum, pathDistance: stats.pathDistance,
      targetDistance: stats.targetDistance, corrections: stats.corrections };
    summary = `命中 ${stats.hits} 个 · 准确率 ${accuracy}% · 平均 ${reaction || '—'} ms`;
  }
  saveResults();
  $('finishDetail').textContent = summary;
  $('arenaFinish').hidden = false;
  updateCompletion();
}
function abortTest() {
  if (!running && !launching) return;
  running = false;
  launching = false;
  pressed = false;
  cancelAnimationFrame(frame);
  $('target').hidden = true;
  $('crosshair').hidden = true;
  $('playHud').hidden = true;
  $('arenaFinish').hidden = true;
  $('arenaStart').hidden = false;
  $('arenaStart').querySelector('small').textContent = '已退出测试，本次成绩未保存 · 点击重新开始';
  $('timerText').textContent = MODES[mode].duration.toFixed(1);
  $('startButton').disabled = false;
  $('retryButton').disabled = false;
  releaseCapture();
}
function updateCompletion() {
  for (const key of Object.keys(MODES)) $(key + 'State').textContent = results[key] ? '已完成' : '未完成';
  const canGenerate = !!activeRound && !activeRound.recommendation && results.grid?.hits >= 5;
  $('generateButton').disabled = !canGenerate;
  $('regenerateButton').disabled = !canGenerate;
  $('roundStatus').textContent = activeRound
    ? `第 ${activeRound.id} 轮 · 测试基准 ${activeRound.sensitivity.toFixed(3)} / ${activeRound.dpi} DPI · ${Object.keys(results).length} 项成绩已保存。${activeRound.recommendation ? '已生成，新值会用于下次测试。' : '完成所需项目后点击生成。'}`
    : '完成测试后会自动保存各项成绩。';
  const missing = Object.keys(MODES).find(key => !results[key]);
  $('nextTestButton').disabled = !activeRound || Object.keys(results).length === 0;
  $('nextTestButton').textContent = activeRound?.recommendation ? '用新值开始复测' : missing ? `继续：${MODES[missing].title}` : '分析本轮并生成';
  $('assessmentStatus').textContent = activeRound?.recommendation
    ? '本轮结果已保存，新值已带入输入框。下一轮完成相同项目后比较。'
    : `${Object.keys(results).length} / 3 项已完成。${missing ? '你可以继续下一项，或完成点击测试后直接生成。' : '三项成绩齐全，点击分析本轮。'}`;
  $('calibrationStage').textContent = activeRound
    ? `校准起点 ${(activeRound.anchor || activeRound.sensitivity).toFixed(3)} · 本轮测试值 ${activeRound.sensitivity.toFixed(3)} · ${activeRound.recommendation ? activeRound.recommendation.status + '，请复测验证' : '先完成测试，再生成建议'}`
    : '首次使用请填写游戏内实际灵敏度，随后开始点击测试。';
  renderRecords();
}
function summarizeResult(key, result) {
  return key === 'track'
    ? `跟随覆盖率 ${result.accuracy}% · 有效跟随 ${Number(result.covered || 0).toFixed(1)} 秒`
    : `命中 ${result.hits} 个 · 准确率 ${result.accuracy}% · 平均 ${result.reaction || '—'} ms`;
}
function renderRecords() {
  const rows = [];
  for (const round of [...rounds].reverse()) {
    for (const [key, result] of Object.entries(round.results)) {
      const count = key === 'track' ? `${Number(result.covered || 0).toFixed(1)} s` : `${Number(result.hits || 0)} / ${Number(result.attempts || 0)}`;
      const trace = key === 'track'
        ? result.trackBiasMs >= 3000 ? '跟枪方向已记录' : '方向样本不足'
        : result.trajectorySamples > 0 ? `${Number(result.trajectorySamples)} 条 · ${result.biasSum > .02 ? '过冲' : result.biasSum < -.02 ? '偏短' : '均衡'}` : `${Number(result.overshoots || 0)} / ${Number(result.undershoots || 0)} 次失误`;
      rows.push(`<tr><td>第 ${Number(round.id)} 轮 · ${MODES[key].title}</td><td>${Number(round.sensitivity).toFixed(3)} / ${Number(round.dpi)}</td><td>${count}</td><td>${Number(result.accuracy)}%</td><td>${Number(result.reaction) > 0 ? Number(result.reaction) + ' ms' : '—'}</td><td>${trace}</td></tr>`);
    }
  }
  $('roundRecords').innerHTML = rows.join('') || '<tr><td colspan="6">还没有完成的测试。点击上方进入全屏开始。</td></tr>';
}
function validateInputs() {
  const dpi = Number($('dpi').value);
  const current = Number($('currentSens').value);
  let error = '';
  if (!Number.isInteger(dpi) || dpi < 400 || dpi > 3200) error = '请输入 400–3200 之间的真实 DPI。';
  else if (!$('currentSens').value.trim() || !Number.isFinite(current) || current < .05 || current > 1.5) error = '当前灵敏度请填 0.05–1.5。';
  $('inputError').textContent = error;
  return error ? null : { dpi, current };
}
function calculateRecommendation(round) {
  return Calibration.recommend(round, rounds, { role: selectedRole, style: $('style').value, pad: $('pad').value });
}
function renderRecommendation(recommendation) {
  const { sensitivity: sens, base, dpi, reason, count } = recommendation;
  const actualEdpi = Math.round(sens * dpi);
  const cm360 = 13062.86 / (sens * dpi);
  const low = clamp(Math.round(sens * .94 * 1000) / 1000, .05, 1.5);
  const high = clamp(Math.round(sens * 1.06 * 1000) / 1000, .05, 1.5);
  $('sensValue').textContent = sens.toFixed(3);
  $('edpiValue').textContent = String(actualEdpi);
  $('cmValue').textContent = cm360.toFixed(1) + ' cm';
  $('rangeValue').textContent = `${low.toFixed(3)}–${high.toFixed(3)}`;
  $('confidenceTag').textContent = `基于 ${count} 项测试`;
  $('reasonText').textContent = reason;
  $('recommendationStatus').textContent = recommendation.status;
  $('baseValue').textContent = `${base.toFixed(3)} → ${sens.toFixed(3)}`;
  const change = recommendation.deltaPct || 0;
  $('changeValue').textContent = `${change > 0 ? '+' : ''}${change.toFixed(1)}%`;
  $('compareValue').textContent = recommendation.comparison
    ? `${recommendation.comparison.deltaPct > 0 ? '+' : ''}${recommendation.comparison.deltaPct.toFixed(1)}% · ${(recommendation.comparison.modes || []).map(key => ({ grid: '点击', micro: '精度', track: '跟枪' })[key]).join(' / ')}`
    : '首轮基准，等待候选复测';
  $('evidenceList').textContent = (recommendation.evidence || []).map(item => `${item.label}：${item.detail}`).join('\n');
  $('confidenceTag').textContent = `${count} 项测试 · ${recommendation.confidence || '需复测'}`;
  $('resultPlaceholder').hidden = true;
  $('resultData').hidden = false;
  $('copyStatus').textContent = '';
}
function generate() {
  if (!activeRound || !results.grid || results.grid.hits < 5) return;
  if (!activeRound.recommendation) {
    activeRound.recommendation = calculateRecommendation(activeRound);
    $('currentSens').value = activeRound.recommendation.sensitivity.toFixed(3);
    $('dpi').value = String(activeRound.dpi);
    saveCurrentSensitivity($('currentSens').value);
    try { localStorage.setItem('valorant-dpi', String(activeRound.dpi)); } catch {}
  }
  renderRecommendation(activeRound.recommendation);
  saveResults();
  updateCompletion();
}

document.querySelectorAll('[data-test]').forEach(button => button.addEventListener('click', () => setMode(button.dataset.test)));
document.querySelectorAll('[data-role]').forEach(button => button.addEventListener('click', () => {
  selectedRole = button.dataset.role;
  document.querySelectorAll('[data-role]').forEach(item => { const active = item === button; item.classList.toggle('selected', active); item.setAttribute('aria-pressed', String(active)); });
}));
document.addEventListener('mousemove', turnView);
document.addEventListener('pointerlockchange', () => {
  if (document.pointerLockElement === arena) beginTest();
  else if (running || launching) abortTest();
});
document.addEventListener('pointerlockerror', startFailed);
document.addEventListener('fullscreenchange', () => {
  if (document.fullscreenElement === arena) { renderScene(); beginTest(); }
  else if (running || launching) abortTest();
});
arena.addEventListener('pointerdown', event => {
  if (!running || document.pointerLockElement !== arena || event.button !== 0) return;
  if (mode === 'track') { pressed = true; return; }
  recordFirstShot();
  stats.attempts++;
  if (onTarget()) {
    stats.hits++;
    stats.reactionTotal += performance.now() - targetBorn;
    placeTarget(performance.now());
  }
  updateLive();
});
window.addEventListener('pointerup', () => { pressed = false; });
window.addEventListener('blur', () => { pressed = false; });
$('startButton').addEventListener('click', startTest);
$('retryButton').addEventListener('click', startTest);
$('generateButton').addEventListener('click', generate);
$('regenerateButton').addEventListener('click', generate);
$('nextRoundButton').addEventListener('click', () => { setMode('grid'); startTest(); });
$('nextTestButton').addEventListener('click', () => {
  const next = activeRound?.recommendation ? 'grid' : Object.keys(MODES).find(key => !results[key]);
  if (next) { setMode(next); startTest(); }
  else { generate(); $('result').scrollIntoView({ behavior: 'smooth', block: 'start' }); }
});
$('currentSens').addEventListener('change', () => {
  saveCurrentSensitivity($('currentSens').value);
  if (activeRound && activeRound.sensitivity !== Number($('currentSens').value)) $('inputError').textContent = '新值会用于下一轮，已有成绩仍按原测试灵敏度保存。';
});
$('copyButton').addEventListener('click', async () => {
  const value = $('sensValue').textContent;
  try { await navigator.clipboard.writeText(value); $('copyStatus').textContent = `已复制 ${value}`; }
  catch { $('copyStatus').textContent = `请手动复制 ${value}`; }
});
try {
  const savedCurrent = Number(localStorage.getItem('valorant-current-sens'));
  if (savedCurrent >= .05 && savedCurrent <= 1.5) $('currentSens').value = savedCurrent.toFixed(3);
  const savedDpi = Number(localStorage.getItem('valorant-dpi'));
  if (Number.isInteger(savedDpi) && savedDpi >= 400 && savedDpi <= 3200) $('dpi').value = String(savedDpi);
} catch {}
const lastRecommendation = [...rounds].reverse().find(round => round.recommendation)?.recommendation;
if (lastRecommendation) renderRecommendation(lastRecommendation);
else $('reasonText').textContent = '分析完整瞄准轨迹与跟枪方向；没有明确方向时，试用当前起点附近的上下候选，再通过相同测试比较选优。';
updateCompletion();
setMode('grid');
renderScene();
$('resultData').querySelector('.sens-context').textContent = '《无畏契约》设置 → 通用 → 鼠标 → 灵敏度：瞄准，输入上方数值';
$('regenerateButton').textContent = '根据本轮成绩生成';
