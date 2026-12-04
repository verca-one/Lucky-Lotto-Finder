'use strict';
/**
 * 로또 6/45 추천번호 알고리즘
 *
 * 사용법
 *   const { recommend } = require('./lotto-algorithm');
 *   const sets = recommend(draws, { count: 5 });
 *
 *   draws : 과거 당첨번호 배열. 오래된 회차 → 최신 회차 순서.
 *           예) [[10,23,29,33,37,40], [9,13,21,25,32,42], ...]  (보너스 번호 제외)
 *
 * 계산 구조 (3단계)
 *   1단계  번호 점수   : 전체 출현 빈도 + 최근 흐름 + 미출현 기간을 통계값으로 환산
 *   2단계  조합 적합도 : 역대 당첨 조합의 구조(합계, 홀짝, 고저, 연번, 끝수, 구간, AC값,
 *                        직전 회차 중복 수)를 학습해 "당첨 조합다운" 정도를 계산
 *   3단계  최종 선별   : 번호 점수 + 조합 적합도 + 동반 출현 궁합을 합산,
 *                        상위 조합 중 서로 겹치지 않게 골라 추천
 */

const N = 45;            // 전체 번호 수
const K = 6;             // 한 조합의 번호 수
const P = K / N;         // 한 회차에 특정 번호가 나올 확률

const DEFAULTS = {
  count: 5,              // 추천 조합 수
  candidates: 30000,     // 후보 조합 생성 수 (많을수록 정밀, 느림)
  recentWindow: 30,      // "최근 흐름"으로 보는 회차 수
  maxOverlap: 2,         // 추천 조합끼리 겹쳐도 되는 번호 수
  seed: null,            // 숫자를 넣으면 같은 입력에 항상 같은 결과
  // 1단계 가중치 (합 1.0)
  wAll: 0.35,            // 전체 빈도
  wRecent: 0.40,         // 최근 흐름
  wGap: 0.25,            // 미출현 기간
  sharpness: 0.55,       // 번호 점수를 뽑기 확률에 반영하는 강도
  // 3단계 가중치 (합 1.0)
  wFit: 0.50,            // 조합 적합도
  wNumber: 0.35,         // 번호 점수 합
  wPair: 0.15,           // 동반 출현 궁합
};

/* ───────────── 공통 도구 ───────────── */

// 시드 고정이 가능한 난수 생성기
function makeRng(seed) {
  if (seed === null || seed === undefined) return Math.random;
  let a = (seed >>> 0) || 1;
  return function () {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

function validate(draws) {
  if (!Array.isArray(draws) || draws.length < 50) {
    throw new Error('과거 당첨번호가 최소 50회차 이상 필요합니다.');
  }
  return draws.map((d, i) => {
    const s = Array.from(new Set(d)).sort((x, y) => x - y);
    if (s.length !== K || s[0] < 1 || s[K - 1] > N || s.some((v) => !Number.isInteger(v))) {
      throw new Error((i + 1) + '번째 회차 데이터가 올바르지 않습니다: ' + JSON.stringify(d));
    }
    return s;
  });
}

/* ───────────── 1단계: 번호 점수 ───────────── */

function numberScores(draws, opt) {
  const n = draws.length;
  const w = Math.min(opt.recentWindow, n);
  const countAll = new Array(N + 1).fill(0);
  const countRecent = new Array(N + 1).fill(0);
  const lastSeen = new Array(N + 1).fill(-1);

  draws.forEach((d, idx) => {
    d.forEach((num) => {
      countAll[num]++;
      if (idx >= n - w) countRecent[num]++;
      lastSeen[num] = idx;
    });
  });

  const sdAll = Math.sqrt(n * P * (1 - P));
  const sdRecent = Math.sqrt(w * P * (1 - P));
  const scores = new Array(N + 1).fill(0);
  const detail = new Array(N + 1).fill(null);

  for (let num = 1; num <= N; num++) {
    // 전체 빈도: 기대 출현 횟수 대비 얼마나 많이 나왔는지 (표준점수)
    const zAll = clamp((countAll[num] - n * P) / sdAll, -3, 3);
    // 최근 흐름: 최근 구간에서의 표준점수
    const zRecent = clamp((countRecent[num] - w * P) / sdRecent, -3, 3);
    // 미출현 기간: 이만큼 안 나올 확률이 낮을수록 점수 상승 (-1 ~ +1)
    const gap = lastSeen[num] < 0 ? n : n - 1 - lastSeen[num];
    const overdue = 1 - Math.pow(1 - P, gap);
    const gapScore = (overdue - 0.5) * 2;

    scores[num] = opt.wAll * zAll + opt.wRecent * zRecent + opt.wGap * gapScore * 1.5;
    detail[num] = { 전체출현: countAll[num], 최근출현: countRecent[num], 미출현회차: gap };
  }
  return { scores, detail };
}

/* ───────────── 2단계: 조합 구조 학습 ───────────── */

function acValue(c) {
  // AC값: 번호 간 차이의 종류 수 - 5. 값이 클수록 불규칙한 조합
  const diffs = new Set();
  for (let i = 0; i < K; i++) for (let j = i + 1; j < K; j++) diffs.add(c[j] - c[i]);
  return diffs.size - (K - 1);
}

function features(c, prev) {
  let sum = 0, odd = 0, low = 0, consec = 0;
  const ends = new Array(10).fill(0);
  const zones = new Set();
  for (let i = 0; i < K; i++) {
    const v = c[i];
    sum += v;
    if (v % 2) odd++;
    if (v <= 22) low++;
    if (i > 0 && v - c[i - 1] === 1) consec++;
    ends[v % 10]++;
    zones.add(Math.min(4, Math.floor((v - 1) / 10)));
  }
  let overlap = 0;
  if (prev) for (let i = 0; i < K; i++) if (prev.indexOf(c[i]) >= 0) overlap++;
  return {
    합계: Math.floor(sum / 10),   // 10 단위 구간
    홀수: odd,
    저번호: low,
    연번: consec,
    끝수중복: Math.max.apply(null, ends),
    구간수: zones.size,
    AC: acValue(c),
    직전중복: overlap,
  };
}

function learnStructure(draws) {
  const tables = {};
  const total = draws.length - 1;
  for (let i = 1; i < draws.length; i++) {
    const f = features(draws[i], draws[i - 1]);
    Object.keys(f).forEach((key) => {
      tables[key] = tables[key] || {};
      tables[key][f[key]] = (tables[key][f[key]] || 0) + 1;
    });
  }
  // 로그 확률로 변환 (한 번도 없던 값은 아주 낮은 확률로 처리)
  const logp = {};
  Object.keys(tables).forEach((key) => {
    const kinds = Object.keys(tables[key]).length + 1;
    logp[key] = { _floor: Math.log(0.5 / (total + 0.5 * kinds)) };
    Object.keys(tables[key]).forEach((val) => {
      logp[key][val] = Math.log((tables[key][val] + 0.5) / (total + 0.5 * kinds));
    });
  });
  return logp;
}

function fitScore(f, logp) {
  let s = 0;
  Object.keys(f).forEach((key) => {
    const t = logp[key];
    s += t[f[key]] !== undefined ? t[f[key]] : t._floor;
  });
  return s;
}

/* ───────────── 동반 출현 궁합 ───────────── */

function pairTable(draws) {
  const n = draws.length;
  const cnt = Array.from({ length: N + 1 }, () => new Array(N + 1).fill(0));
  draws.forEach((d) => {
    for (let i = 0; i < K; i++) for (let j = i + 1; j < K; j++) cnt[d[i]][d[j]]++;
  });
  const pPair = (K * (K - 1)) / (N * (N - 1));
  const mean = n * pPair;
  const sd = Math.sqrt(n * pPair * (1 - pPair));
  return function (c) {
    let z = 0;
    for (let i = 0; i < K; i++) for (let j = i + 1; j < K; j++) {
      z += clamp((cnt[c[i]][c[j]] - mean) / sd, -3, 3);
    }
    return z / 15;
  };
}

/* ───────────── 후보 생성 ───────────── */

function sampleCombo(weights, rng) {
  // 점수 가중치에 따라 중복 없이 6개 추출
  const w = weights.slice();
  let total = 0;
  for (let i = 1; i <= N; i++) total += w[i];
  const picked = [];
  for (let k = 0; k < K; k++) {
    let r = rng() * total, chosen = N;
    for (let i = 1; i <= N; i++) {
      if (w[i] === 0) continue;
      r -= w[i];
      if (r <= 0) { chosen = i; break; }
    }
    while (w[chosen] === 0) chosen--;   // 부동소수 오차 대비
    picked.push(chosen);
    total -= w[chosen];
    w[chosen] = 0;
  }
  return picked.sort((a, b) => a - b);
}

function standardize(arr) {
  const m = arr.reduce((a, b) => a + b, 0) / arr.length;
  const sd = Math.sqrt(arr.reduce((a, b) => a + (b - m) * (b - m), 0) / arr.length) || 1;
  return arr.map((v) => (v - m) / sd);
}

/* ───────────── 3단계: 최종 추천 ───────────── */

function recommend(rawDraws, options) {
  const opt = Object.assign({}, DEFAULTS, options || {});
  const draws = validate(rawDraws);
  const rng = makeRng(opt.seed);
  const latest = draws[draws.length - 1];

  const { scores, detail } = numberScores(draws, opt);
  const logp = learnStructure(draws);
  const pairScore = pairTable(draws);
  const pastSet = new Set(draws.map((d) => d.join(',')));

  const weights = new Array(N + 1).fill(0);
  for (let i = 1; i <= N; i++) weights[i] = Math.exp(opt.sharpness * scores[i]);

  // 후보 생성 및 채점
  const seen = new Set();
  const cands = [];
  let guard = 0;
  while (cands.length < opt.candidates && guard < opt.candidates * 5) {
    guard++;
    const c = sampleCombo(weights, rng);
    const key = c.join(',');
    if (seen.has(key) || pastSet.has(key)) continue;   // 중복·역대 1등 조합 제외
    seen.add(key);
    const f = features(c, latest);
    cands.push({
      numbers: c,
      fit: fitScore(f, logp),
      num: c.reduce((a, v) => a + scores[v], 0),
      pair: pairScore(c),
      구조: f,
    });
  }

  const zFit = standardize(cands.map((c) => c.fit));
  const zNum = standardize(cands.map((c) => c.num));
  const zPair = standardize(cands.map((c) => c.pair));
  cands.forEach((c, i) => {
    c.total = opt.wFit * zFit[i] + opt.wNumber * zNum[i] + opt.wPair * zPair[i];
  });
  cands.sort((a, b) => b.total - a.total);

  // 상위부터, 이미 고른 조합과 많이 겹치지 않는 것만 채택
  const result = [];
  for (let i = 0; i < cands.length && result.length < opt.count; i++) {
    const c = cands[i];
    const ok = result.every((r) => r.numbers.filter((v) => c.numbers.indexOf(v) >= 0).length <= opt.maxOverlap);
    if (!ok) continue;
    result.push({
      numbers: c.numbers,
      점수: Math.round(c.total * 100) / 100,
      상위퍼센트: Math.round(((i + 1) / cands.length) * 10000) / 100,
      구조: Object.assign({}, c.구조, { 합계: c.numbers.reduce((a, v) => a + v, 0) }),
    });
  }

  return {
    추천: result,
    번호순위: scores
      .map((s, num) => ({ 번호: num, 점수: Math.round(s * 100) / 100, ...(detail[num] || {}) }))
      .slice(1)
      .sort((a, b) => b.점수 - a.점수),
    분석회차수: draws.length,
  };
}

module.exports = { recommend, numberScores, features, acValue, DEFAULTS };
