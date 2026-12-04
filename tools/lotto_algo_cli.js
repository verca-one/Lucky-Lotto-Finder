// lotto-algorithm.js 를 파이썬 워커(research_no_overlap.py)가 부르는 창구 — stdin {draws, options} → stdout [{numbers, score}]
const { recommend } = require('../lotto-algorithm.js');
let raw = '';
process.stdin.on('data', (c) => (raw += c)).on('end', () => {
  const { draws, options } = JSON.parse(raw);
  process.stdout.write(JSON.stringify(recommend(draws, options).추천.map((x) => ({ numbers: x.numbers, score: x.점수 }))));
});
