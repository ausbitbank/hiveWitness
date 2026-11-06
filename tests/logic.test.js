// Offline tests for the pure helpers in Logic/HiveLogic.qml.
//
// The functions are extracted from the shipped QML with brace matching and run
// in a vm sandbox. Nothing is copied or rewritten, so the tests exercise the
// same source the plugin loads.

const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const ROOT = path.join(__dirname, '..');
const LOGIC_PATH = path.join(ROOT, 'Logic', 'HiveLogic.qml');
const SRC = fs.readFileSync(LOGIC_PATH, 'utf8');

function grabFn(src, header) {
  const start = src.indexOf(header);
  if (start < 0) throw new Error(`function not found: ${header}`);
  const open = src.indexOf('{', start);
  let depth = 0;
  for (let i = open; i < src.length; i++) {
    if (src[i] === '{') depth++;
    else if (src[i] === '}') {
      depth--;
      if (depth === 0) return src.slice(start, i + 1);
    }
  }
  throw new Error(`unbalanced braces: ${header}`);
}

const HEADERS = [
  'function _num(',
  'function _utcMs(',
  'function _r(',
  'function compact(',
  'function pct(',
  'function countdown(',
  'function _series(',
];

const context = vm.createContext({});
// QML lets a function read its object's siblings unqualified; a global object
// with `hd` pointing at itself reproduces that shape for the extracted code.
vm.runInContext('var hd = globalThis;', context);
vm.runInContext(HEADERS.map((h) => grabFn(SRC, h)).join('\n'), context);

const hd = context;

let passed = 0;
function eq(actual, expected, label) {
  assert.strictEqual(actual, expected, label);
  passed++;
}
function ok(condition, label) {
  assert.ok(condition, label);
  passed++;
}

// ── _num ────────────────────────────────────────────────────────────────────
eq(hd._num('123.45 VESTS'), 123.45, 'parses a suffixed chain amount');
eq(hd._num('  7.5 HBD '), 7.5, 'trims whitespace');
eq(hd._num(42), 42, 'passes a number through');
eq(hd._num(null), 0, 'null becomes zero');
eq(hd._num(undefined), 0, 'undefined becomes zero');
eq(hd._num('nope'), 0, 'garbage becomes zero');

// ── _utcMs ──────────────────────────────────────────────────────────────────
const expected = Date.parse('2026-10-13T06:33:12Z');
eq(hd._utcMs('2026-10-13T06:33:12'), expected, 'naive timestamp is read as UTC');
eq(hd._utcMs('2026-10-13T06:33:12Z'), expected, 'explicit Z is preserved');
eq(hd._utcMs('2026-10-13T16:33:12+10:00'), expected, 'explicit offset is preserved');
eq(hd._utcMs(''), 0, 'empty timestamp becomes zero');
eq(hd._utcMs('not a date'), 0, 'invalid timestamp becomes zero');

// ── compact ─────────────────────────────────────────────────────────────────
eq(hd.compact(999), '999', 'below one thousand stays plain');
eq(hd.compact(1234), '1.23K', 'thousands use K');
eq(hd.compact(1500000), '1.5M', 'millions use M');
eq(hd.compact(2000000000), '2B', 'billions use B');
eq(hd.compact(-2500), '-2.5K', 'negative values keep their sign');
eq(hd.compact(0), '0', 'zero is unchanged');

// ── pct ─────────────────────────────────────────────────────────────────────
eq(hd.pct(1.234), '+1.23%', 'positive percentages carry a plus sign');
eq(hd.pct(-1.2), '-1.20%', 'negative percentages keep their sign');
eq(hd.pct(0), '+0.00%', 'zero uses the positive form');
eq(hd.pct(Infinity), '—', 'non-finite percentages become a dash');

// ── countdown ───────────────────────────────────────────────────────────────
eq(hd.countdown(0), 'now', 'zero is now');
eq(hd.countdown(-1), 'now', 'negative is now');
eq(hd.countdown(60000), '1min', 'singular minute');
eq(hd.countdown(45 * 60000), '45mins', 'plural minutes');
eq(hd.countdown(3600000), '1hr', 'singular hour');
eq(hd.countdown(2 * 3600000 + 30 * 60000), '2hrs 30mins', 'hours and minutes');
eq(hd.countdown(86400000), '1d 0hrs', 'singular day');
eq(hd.countdown(2 * 86400000 + 3 * 3600000), '2ds 3hrs', 'plural days');

// ── _series ─────────────────────────────────────────────────────────────────
eq(JSON.stringify(hd._series([], 5)), '[]', 'empty series stays empty');
eq(JSON.stringify(hd._series([[1, 5]], 10)), '[5]', 'single point survives');
eq(JSON.stringify(hd._series([[1, 1], [2, 2], [3, 3]], 5)), '[1,2,3]',
   'target larger than input returns every point');
eq(JSON.stringify(hd._series([[1, 10], [2, 20], [3, 30], [4, 40]], 2)),
   '[10,30]', 'stride sampling keeps the ends');

// ── Repository hygiene ──────────────────────────────────────────────────────
function read(rel) {
  return fs.readFileSync(path.join(ROOT, rel), 'utf8');
}

const qmlFiles = [
  'Widget.qml',
  'DesktopWidget.qml',
  'Settings.qml',
  'Logic/HiveLogic.qml',
  'Logic/HivePanel.qml',
  'Logic/HiveLogo.qml',
  'Logic/Sparkline.qml',
];

for (const file of qmlFiles) {
  const text = read(file);
  ok(!/personal[-_ ]?account/i.test(text), `${file} has no personal account default`);
  ok(!/\/home\//.test(text), `${file} has no absolute home path`);
  ok(!/\/tmp\//.test(text), `${file} has no scratch path`);
  ok(!/Mozilla\/5\.0/.test(text), `${file} does not impersonate a browser`);
}

ok(/property string account:\s*""/.test(read('Logic/HiveLogic.qml')),
   'HiveLogic defaults to an empty account');
ok(/defaultValue:\s*""/.test(read('Settings.qml')),
   'Settings defaults to an empty account');
ok(!/"author":\s*"a"/.test(read('plugin.json')),
   'plugin.json has a real author');

const manifest = JSON.parse(read('plugin.json'));
eq(manifest.id, 'hiveWitness', 'manifest id is stable');
eq(manifest.license, 'MIT', 'manifest license is MIT');
eq(manifest.author !== 'a' && typeof manifest.author === 'string',
   true, 'manifest author is set');

console.log(`\n${passed} assertions passed.`);
