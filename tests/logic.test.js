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
  'function amount(',
  'function pct(',
  'function countdown(',
  'function ago(',
  'function _shortDate(',
  'function _stale(',
  'function _series(',
  'function _explorerBase(',
  'function _profileUrl(',
  'function _witnessUrl(',
  'function _rpcUrl(',
  'function _flag(',
  'function _trackMissed(',
  'function _trackRank(',
  'function _resetTrackers(',
  'function _stateKey(',
  'function _loadAlertState(',
  'function _saveAlertState(',
  'function _explorerName(',
  'function _blocksSince(',
  'function _witnessRole(',
  'function _apr(',
  'function barParts(',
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

// ── amount ──────────────────────────────────────────────────────────────────
eq(hd.amount(1.099), '1.099', 'small amounts keep three decimals');
eq(hd.amount(1234.567), '1,234.567', 'thousands are grouped below 10k');
eq(hd.amount(9999.999), '9,999.999', 'just under ten thousand stays exact');
eq(hd.amount(52156.609), '52.16K', 'large amounts compact');
eq(hd.amount(-1234.5), '-1,234.500', 'negative amounts keep their sign');
eq(hd.amount(0), '0.000', 'zero is still three decimals');
eq(hd.amount(NaN), '—', 'non-finite amounts become a dash');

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

// ── ago ─────────────────────────────────────────────────────────────────────
eq(hd.ago(0), '0s ago', 'zero is now');
eq(hd.ago(-500), '0s ago', 'a future chain time reads as now');
eq(hd.ago(45000), '45s ago', 'seconds');
eq(hd.ago(120000), '2m ago', 'minutes');
eq(hd.ago(2 * 3600000), '2h ago', 'hours');
eq(hd.ago(2 * 86400000), '2d ago', 'days');
eq(hd.ago(NaN), '', 'non-finite age is blank');

// ── _shortDate ──────────────────────────────────────────────────────────────
eq(hd._shortDate(Date.UTC(2027, 1, 3)), '3 Feb 27', 'a UTC date is short');
eq(hd._shortDate(0), '', 'a zero timestamp has no date');
eq(hd._shortDate(NaN), '', 'a non-finite timestamp has no date');

// ── _stale ──────────────────────────────────────────────────────────────────
eq(hd._stale(31 * 60000, 15, 30 * 60000), true,
   'past two 15-minute windows is stale');
eq(hd._stale(29 * 60000, 15, 30 * 60000), false,
   'inside the 30-minute floor is fresh');
eq(hd._stale(5 * 3600000, 180, 15 * 60000), false,
   'inside two long windows is fresh');
eq(hd._stale(7 * 3600000, 180, 15 * 60000), true,
   'past two long windows is stale');
eq(hd._stale(-1, 15, 30 * 60000), false, 'a negative age is fresh');
eq(hd._stale(NaN, 15, 30 * 60000), false, 'a non-finite age is fresh');

// ── _series ─────────────────────────────────────────────────────────────────
eq(JSON.stringify(hd._series([], 5)), '[]', 'empty series stays empty');
eq(JSON.stringify(hd._series([[1, 5]], 10)), '[5]', 'single point survives');
eq(JSON.stringify(hd._series([[1, 1], [2, 2], [3, 3]], 5)), '[1,2,3]',
   'target larger than input returns every point');
eq(JSON.stringify(hd._series([[1, 10], [2, 20], [3, 30], [4, 40]], 2)),
   '[10,40]', 'stride sampling keeps both ends');
eq(hd._series([[1, 10], [2, 20], [3, 30], [4, 40]], 2)[1], 40,
   'the newest sample is the final chart point');

// ── explorer links ──────────────────────────────────────────────────────────
eq(hd._explorerBase('https://banksia.io/'), 'https://banksia.io',
   'a trailing slash is stripped');
eq(hd._explorerBase('  https://example.org/hive//  '), 'https://example.org/hive',
   'a path prefix is kept without trailing slashes');
eq(hd._explorerBase('javascript:alert(1)'), 'https://banksia.io',
   'a non-http scheme falls back to Banksia');
eq(hd._explorerBase('https://bad host'), 'https://banksia.io',
   'whitespace falls back to Banksia');
eq(hd._explorerBase('https://example.org/?ref=1'), 'https://banksia.io',
   'a query string is rejected rather than pasted before the route');
eq(hd._explorerBase(''), 'https://banksia.io', 'an empty base falls back to Banksia');
eq(hd._profileUrl('https://banksia.io', 'AusBitBank'),
   'https://banksia.io/@ausbitbank', 'profile URL normalises the name');
eq(hd._profileUrl('https://banksia.io', 'not a name'), '',
   'an invalid name builds no URL');
eq(hd._witnessUrl('https://banksia.io', 'ausbitbank'),
   'https://banksia.io/witness/ausbitbank', 'witness URL uses the witness route');
eq(hd._explorerName('https://banksia.io'), 'banksia.io',
   'default explorer name is the host');
eq(hd._explorerName('https://www.example.org/hive'), 'example.org',
   'a custom host drops www and any path');
eq(hd._explorerName('not a url'), 'banksia.io',
   'an invalid base falls back to the Banksia name');

// ── RPC URLs ────────────────────────────────────────────────────────────────
eq(hd._rpcUrl('https://api.hive.blog', 'https://fallback'),
   'https://api.hive.blog', 'a valid primary is kept');
eq(hd._rpcUrl('  https://api.hive.blog/  ', 'https://fallback'),
   'https://api.hive.blog', 'a trailing slash is stripped');
eq(hd._rpcUrl('', 'https://fallback'), 'https://fallback',
   'an empty primary falls back');
eq(hd._rpcUrl('javascript:alert(1)', 'https://fallback'), 'https://fallback',
   'a non-http scheme is rejected');
eq(hd._rpcUrl('https://bad host', 'https://fallback'), 'https://fallback',
   'whitespace is rejected');

// ── notification flags ──────────────────────────────────────────────────────
eq(hd._flag(true), true, 'a real boolean is accepted');
eq(hd._flag('true'), true, 'the string true is accepted');
eq(hd._flag(1), true, 'the number 1 is accepted');
eq(hd._flag('1'), true, 'the string 1 is accepted');
eq(hd._flag(false), false, 'false is rejected');
eq(hd._flag('false'), false, 'the string false is not truthy');
eq(hd._flag(undefined), false, 'undefined is rejected');
eq(hd._flag('yes'), false, 'unknown strings are rejected');

// ── notification tracking ───────────────────────────────────────────────────
// _track* call hd._notify and hd.fmt at runtime; stub those so the comparison
// logic can be exercised without a notification daemon.
vm.runInContext(
  'hd._notify = function (s, b) { hd.lastNotify = { summary: s, body: b } };' +
  'hd.fmt = function (n) { return String(n) };',
  context);

hd.isWitness = true;
hd.accountName = 'ausbitbank';
hd.rank = 11;
hd._prevRank = 12;
hd.missedBlocks = 11;
hd._prevMissed = 10;
hd.notifyMissed = true;
hd.notifyRank = true;
hd.lastNotify = null;

hd._trackMissed();
eq(hd._prevMissed, 11, 'missed baseline advances');
eq(hd.lastNotify.summary, 'HIVE witness missed 1 block',
   'a single missed block is singular');
eq(hd.lastNotify.body.indexOf('@ausbitbank missed 1 block (total 11)'), 0,
   'the missed body names the account and total');

hd.lastNotify = null;
hd._trackRank();
eq(hd._prevRank, 11, 'rank baseline advances');
eq(hd.lastNotify.summary, 'HIVE witness rank changed',
   'a rank move produces an alert');
eq(hd.lastNotify.body, '@ausbitbank moved from #12 to #11',
   'the rank body names both positions');

hd._prevMissed = -1;
hd._prevRank = -1;
hd.lastNotify = null;
hd._trackMissed();
hd._trackRank();
eq(hd.lastNotify, null, 'the first poll only records a baseline');
eq(hd._prevMissed, 11, 'first-poll missed baseline is recorded');
eq(hd._prevRank, 11, 'first-poll rank baseline is recorded');

hd.notifyMissed = false;
hd.missedBlocks = 13;
hd._prevMissed = 11;
hd.lastNotify = null;
hd._trackMissed();
eq(hd.lastNotify, null, 'a disabled missed alert stays silent');
eq(hd._prevMissed, 13, 'the baseline still advances while alerts are off');

hd.notifyMissed = true;
hd.missedBlocks = 15;
hd._prevMissed = 13;
hd.lastNotify = null;
hd._trackMissed();
eq(hd.lastNotify.summary, 'HIVE witness missed 2 blocks',
   'multiple missed blocks are plural');

hd.rank = -2;
hd._prevRank = 11;
hd.lastNotify = null;
hd._trackRank();
eq(hd.lastNotify, null, 'an unresolved rank does not alert');
eq(hd._prevRank, 11, 'an unresolved rank leaves the baseline alone');

// A rank alert inside the configured cooldown is suppressed, but the baseline
// still advances so the next move after the cooldown can alert.
hd.notifyRank = true;
hd.alertCooldown = 30;
hd.rank = 11;
hd._prevRank = 12;
hd._lastRankNotify = Date.now();
hd.lastNotify = null;
hd._trackRank();
eq(hd.lastNotify, null, 'a rank alert inside the cooldown is suppressed');
eq(hd._prevRank, 11, 'the baseline advances during the cooldown');

hd.rank = 10;
hd._prevRank = 11;
hd._lastRankNotify = Date.now() - 31 * 60000;
hd.lastNotify = null;
hd._trackRank();
ok(hd.lastNotify !== null, 'the next rank alert fires after the cooldown');

hd._prevMissed = 7;
hd._prevRank = 9;
hd._resetTrackers();
eq(hd._prevMissed, -1, 'an account change clears the missed baseline');
eq(hd._prevRank, -1, 'an account change clears the rank baseline');

// ── persisted alert baselines ───────────────────────────────────────────────
hd.accountName = 'ausbitbank';
hd.hostPluginId = 'hiveWitness';
hd.notificationsEnabled = true;
hd.hostService = {
  data: {
    'lastMissed:ausbitbank': 2570,
    'lastRank:ausbitbank': 11
  },
  loadPluginState: function (id, key, fallback) {
    return this.data[key] !== undefined ? this.data[key] : fallback;
  },
  savePluginState: function (id, key, value) {
    this.data[key] = value;
  }
};

hd._alertStateLoaded = false;
hd._prevMissed = -1;
hd._prevRank = -1;
hd._loadAlertState();
eq(hd._prevMissed, 2570, 'a persisted missed baseline is restored');
eq(hd._prevRank, 11, 'a persisted rank baseline is restored');
eq(hd._alertStateLoaded, true, 'the state is only loaded once');

hd._prevMissed = 2575;
hd._prevRank = 9;
hd._saveAlertState();
eq(hd.hostService.data['lastMissed:ausbitbank'], 2575,
   'the missed baseline is saved');
eq(hd.hostService.data['lastRank:ausbitbank'], 9,
   'the rank baseline is saved');

hd.accountName = 'someone';
eq(hd._stateKey('lastRank'), 'lastRank:someone',
   'state keys are namespaced by account');

// ── witness health ──────────────────────────────────────────────────────────
eq(hd._blocksSince(112328705, 112328694), 11, 'block gap from the same poll');
eq(hd._blocksSince(100, 0), 0, 'an unset last block reads as zero');
eq(hd._blocksSince(90, 100), 0, 'a head behind the last block clamps to zero');
eq(hd._blocksSince(NaN, 10), 0, 'non-finite block numbers read as zero');

eq(hd._witnessRole(0, 20), '', 'no rank means no role');
eq(hd._witnessRole(1, 20), 'elected', 'the top of the list is elected');
eq(hd._witnessRole(20, 20), 'elected', 'rank 20 is still elected');
eq(hd._witnessRole(21, 20), 'backup', 'rank 21 is a backup, not a guaranteed slot');
eq(hd._witnessRole(22, 20), 'backup', 'rank 22 is a backup');
eq(hd._witnessRole(22, 0), 'backup', 'a missing schedule limit falls back to 20');

eq(hd._apr(800), 8, '800 basis points is 8 percent');
eq(hd._apr(1500), 15, '1500 basis points is 15 percent');
eq(hd._apr(0), 0, 'zero basis points is zero');
eq(hd._apr('nope'), 0, 'garbage basis points is zero');

// ── bar pill ────────────────────────────────────────────────────────────────
hd.accountName = 'ausbitbank';
hd.hasAccount = true;
hd.errorText = '';
hd.isWitness = false;
hd.valueCompact = '$12.3K';
hd.rankText = '#42';
hd.votesHp = 1234567;

eq(JSON.stringify(hd.barParts('rank_votes')), '["ausbitbank"]',
   'a non-witness falls back to the account name');
eq(JSON.stringify(hd.barParts('rank')), '["ausbitbank"]',
   'a non-witness has no rank to show');
eq(JSON.stringify(hd.barParts('value')), '["$12.3K"]',
   'a non-witness honours the value mode');
eq(JSON.stringify(hd.barParts('rank_value')), '["$12.3K"]',
   'a non-witness with no rank still shows value');

hd.isWitness = true;
eq(JSON.stringify(hd.barParts('rank_votes')), '["#42","1.23M"]',
   'a witness shows rank and votes');
eq(JSON.stringify(hd.barParts('rank_value')), '["#42","$12.3K"]',
   'a witness shows rank and value');
eq(JSON.stringify(hd.barParts('value')), '["$12.3K"]',
   'a witness can show value only');
hd.valueCompact = '';
eq(JSON.stringify(hd.barParts('rank_value')), '["#42"]',
   'a missing price drops back to rank');

hd.accountName = '';
eq(JSON.stringify(hd.barParts('rank')), '["set account"]',
   'an empty account prompts for one');
hd.accountName = 'ausbitbank';
hd.hasAccount = false;
hd.errorText = 'No such account';
eq(JSON.stringify(hd.barParts('rank')), '["···"]',
   'a failed lookup shows the placeholder');

// ── Repository hygiene ──────────────────────────────────────────────────────
function read(rel) {
  return fs.readFileSync(path.join(ROOT, rel), 'utf8');
}

const qmlFiles = [
  'Daemon.qml',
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
  ok(!/DankIcon/.test(text), `${file} uses DIcon, not the deprecated shim`);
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
eq(manifest.requires_dms, '>=2.0.0', 'manifest requires the DIcon-era shell');
eq(manifest.components.daemon, './Daemon.qml', 'manifest keeps a single daemon');
eq(manifest.author !== 'a' && typeof manifest.author === 'string',
   true, 'manifest author is set');

console.log(`\n${passed} assertions passed.`);
