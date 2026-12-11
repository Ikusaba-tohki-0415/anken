ObjC.import('Foundation');
ObjC.import('stdlib');

const HOME = $.NSHomeDirectory().js;
const PLUGIN = ObjC.unwrap($.NSProcessInfo.processInfo.arguments.objectAtIndex(3)).replace(/\/bin\/anken\.js$/, '');

const CONFIG = (() => {
  const file = env('ANKEN_CONFIG');
  const c = Object.assign({
    root: HOME + '/Documents/案件',
    desktop: HOME + '/Desktop',
    settings: (env('CLAUDE_CONFIG_DIR') || HOME + '/.claude') + '/settings.json',
    recordLimitSec: 30 * 60,
    zipLimitBytes: 1024 ** 3,
    recordArea: ['-D', '1'],
    screenAccess: null,
    reveal: ['/usr/bin/open', '-R'],
  }, file ? JSON.parse(readText(file)) : {});
  c.state = c.state || c.root + '/.anken-state';
  return c;
})();

const RECORD = /^決定記録\/(\d{4})-[^/]+\.md$/;

const FILES = [
  { pattern: /^理想\.md$/, by: 'ai', label: '理想.md' },
  { pattern: /^今の状況\.md$/, by: 'ai', label: '今の状況.md' },
  { pattern: /^用語集\.md$/, by: 'ai', label: '用語集.md' },
  { pattern: RECORD, by: 'ai', label: '決定記録/0001-<決めたことの題>.md', note: '番号は、今ある最大の番号に1を足す', create: nextRecord },
  { pattern: /^作業動画\/[^/]+\.mov$/, by: 'anken', label: '作業動画/<作業名>.mov', note: '録画で作られる。AI は書かない' },
];

const TOOLS = {
  Read: 'path',
  Write: 'path',
  Edit: 'path',
  MultiEdit: 'path',
  NotebookEdit: 'path',
  Bash: 'bash',
  Skill: 'allow',
  ToolSearch: 'allow',
  WebSearch: 'allow',
  WebFetch: 'allow',
  AskUserQuestion: 'allow',
  TodoWrite: 'allow',
  TaskCreate: 'allow',
  TaskGet: 'allow',
  TaskList: 'allow',
  TaskUpdate: 'allow',
  'mcp__*': 'pass',
};

const RENAME_SWAP = 0x2;
const RENAME_EXCL = 0x4;

const VERBS = {
  list: { run: list },
  start: { name: true, run: start },
  resume: { name: true, run: resume },
  'record-start': { name: true, run: recordStart },
  'record-stop': { run: recordStop },
  zip: { run: zip },
  setup: { run: setup },
};

const REASONS = {
  crash: '安全の確認でエラーが起きたため、この操作を止めました。もう一度試しても止まる場合は、管理者に伝えてください。',
  onlyFiles: () => {
    const ai = FILES.filter(f => f.by === 'ai');
    return `この案件に書けるのは、${ai.map(f => f.label).join('、')} の${ai.length}種類だけです。`;
  },
  recordNumber: n => `決定記録の番号は ${n} にしてください。今ある最大の番号に1を足した番号にします。`,
  outsideAnken: anken => `案件の作業中は、今の案件「${anken}」のフォルダの中にだけ書けます。`,
  noAnken: 'まだ案件が選ばれていません。/はじめる か /つづき で案件を選んでください。',
  otherAnken: '案件の作業中は、ほかの案件のファイルは読めません。',
  protected: '案件の置き場所とプラグインのフォルダには、ここからは書けません。案件の文書は /はじめる か /つづき を使ってから書いてください。',
  unclearPath: 'このパスは、リンクや「..」のせいで行き先がはっきりしないため止めました。「..」を使わないフルパスで指定してください。',
  tool: '案件の作業中は、この機能は使えません。ほかの使える機能で続けてください。',
  bash: '案件の作業中は、コマンドは使えません。案件の操作は /はじめる か /つづき から行ってください。',
  badName: '名前は1〜40文字にしてください。先頭の「.」と、記号（/ \\ " \' $ ` ; & |）や改行は使えません。',
  noSession: 'このアプリでは使えません。Claude Code の中から使ってください。',
  noVerb: verb => `この操作はありません: ${verb}`,
  exists: name => `「${name}」という名前のものが、もう置き場所にあります。別の名前にするか、/つづき で開いてください。`,
  noSuchAnken: name => `「${name}」という案件はありません。`,
  noScreenAccess: '画面収録の許可がありません。システム設定の「プライバシーとセキュリティ」>「画面収録」で Claude を許可してから、Claude を開き直してください。',
  screenRequested: 'まだ許可がありません。録画を使うには許可が要ります。出てきた画面からシステム設定を開き、「画面収録」で Claude をオンにしてください。そのあと、Claude アプリを一度終了して開き直してください。',
  recordFailed: '録画を始められませんでした。画面収録の許可を確かめてください。',
  recordBusy: '別のところで録画を始めたり止めたりしているところです。終わるまで少し待ってから、もう一度試してください。',
  stillSaving: '録画の保存が終わりません。少し待ってから、もう一度止めてください。',
  convertFailed: detail => `動画にできませんでした。もう一度止めると、やり直します。（${detail}）`,
  noRaw: '録画のファイルが見つかりませんでした。録画は残っていません。',
  recording: '録画中のため、zip を作りませんでした。先に録画を止めてください。',
  nothingToZip: 'この案件には、まだ渡せるファイルがありません。',
  failed: cmd => `${cmd} が失敗しました。もう一度試しても失敗する場合は、管理者に伝えてください。`,
  settingsBusy: (file, backup) => `設定ファイルがほかのアプリに何度も書き換えられていて、設定できませんでした: ${file}。少し待ってから、もう一度試してください。${backup ? `直前の中身は ${backup} に残してあります。管理者に伝えてください。` : ''}`,
  brokenSettings: file => `設定ファイルが壊れているため、書き換えずに止めました: ${file}。管理者に伝えてください。`,
};

const HOOKS = {
  'session-start': () => ({
    hookEventName: 'SessionStart',
    additionalContext: [readText(PLUGIN + '/prompts/role.md'), ...fileList()].join('\n'),
  }),
  'pre-tool-use': () => {
    let verdict;
    try {
      verdict = judge(JSON.parse(readStdin()));
    } catch (e) {
      verdict = deny(REASONS.crash);
    }
    return verdict && { hookEventName: 'PreToolUse', ...verdict };
  },
};

const ALLOW = { permissionDecision: 'allow' };

function deny(reason) {
  return { permissionDecision: 'deny', permissionDecisionReason: reason };
}

function judge({ session_id, tool_name, tool_input, cwd }) {
  const state = readState(session_id);
  const kind = toolKind(tool_name);
  if (kind === 'path') {
    const paths = targets(tool_input.file_path || tool_input.notebook_path, cwd);
    if (!paths) return deny(REASONS.unclearPath);
    const verdicts = paths.map(path => judgePath(tool_name, path, state));
    return verdicts.find(v => v && v !== ALLOW) || (verdicts.includes(null) ? null : ALLOW);
  }
  if (kind === 'bash') return judgeBash(tool_input.command, state);
  if (!state || kind === 'pass') return null;
  return kind === 'allow' ? ALLOW : deny(REASONS.tool);
}

function toolKind(name) {
  if (Object.hasOwn(TOOLS, name)) return TOOLS[name];
  const prefix = Object.keys(TOOLS).find(k => k.endsWith('*') && name.startsWith(k.slice(0, -1)));
  return prefix ? TOOLS[prefix] : 'deny';
}

function judgeBash(command, state) {
  const head = `"${PLUGIN}/bin/anken" `;
  const m = command.startsWith(head) && /^([a-z-]+)(?: "([^"]*)")?$/.exec(command.slice(head.length));
  const verb = m && Object.hasOwn(VERBS, m[1]) && VERBS[m[1]];
  if (verb && !!verb.name === (m[2] !== undefined)) return m[2] === undefined || validName(m[2]) ? ALLOW : deny(REASONS.badName);
  return state ? deny(REASONS.bash) : null;
}

function judgePath(tool_name, path, state) {
  const root = normalizePath(CONFIG.root);
  const dir = state && state.anken && root + '/' + state.anken.normalize('NFC');
  if (tool_name === 'Read') {
    if (state && inside(path, normalizePath(PLUGIN))) return ALLOW;
    if (!state || !inside(path, root)) return null;
    if (!dir) return deny(REASONS.noAnken);
    return inside(path, dir) ? ALLOW : deny(REASONS.otherAnken);
  }
  if (!state) return [root, normalizePath(PLUGIN)].some(d => inside(path, d)) ? deny(REASONS.protected) : null;
  if (!dir) return deny(REASONS.noAnken);
  if (!inside(path, dir)) return deny(REASONS.outsideAnken(state.anken));
  const rel = path.slice(dir.length + 1);
  const row = FILES.find(f => f.pattern.test(rel));
  if (!row || row.by !== 'ai') return deny(REASONS.onlyFiles());
  const broken = row.create && !exists(path) && row.create(dir, rel);
  return broken ? deny(broken) : ALLOW;
}

function nextRecord(dir, rel) {
  const numbers = listDir(dir + '/決定記録').map(n => RECORD.exec('決定記録/' + n)).filter(Boolean).map(m => +m[1]);
  const next = Math.max(0, ...numbers) + 1;
  return +RECORD.exec(rel)[1] === next ? null : REASONS.recordNumber(String(next).padStart(4, '0'));
}

function list() {
  const names = ankenNames();
  const lines = names.length ? [`案件（${names.length}件）:`, ...names.map(n => `- ${n}`)] : ['まだ案件はありません。'];
  return { anken: null, out: [`案件の置き場所: ${CONFIG.root}`, ...lines].join('\n') };
}

function start(name) {
  const dir = CONFIG.root + '/' + name;
  makeDir(CONFIG.root);
  if (!$.NSFileManager.defaultManager.createDirectoryAtPathWithIntermediateDirectoriesAttributesError(dir, false, $(), null)) {
    throw new Error(exists(dir) ? REASONS.exists(name) : 'フォルダを作れません: ' + dir);
  }
  return { anken: name, out: `案件「${name}」を作りました: ${dir}`, undo: () => $.NSFileManager.defaultManager.removeItemAtPathError(dir, null) };
}

function resume(name) {
  if (!ankenNames().includes(name)) throw new Error(REASONS.noSuchAnken(name));
  const dir = CONFIG.root + '/' + name;
  const files = filesIn(dir).filter(p => !isDir(dir + '/' + p)).map(p => p.normalize('NFC')).sort();
  const lines = files.length ? ['中のファイル:', ...files.map(f => `- ${f}`)] : ['中のファイルは、まだありません。'];
  return { anken: name, out: [`案件「${name}」を開きました: ${dir}`, ...lines].join('\n') };
}

const LOCK_EX = 2;
const LOCK_NB = 4;
const RECORDER = '/usr/sbin/screencapture';
const LAUNCH = 'nohup "${@:3}" </dev/null >/dev/null 2>&1 & rec=$!; disown; nohup /bin/zsh -c "$1" anken-watchdog $rec $2 "${@[-1]}" </dev/null >/dev/null 2>&1 & print $rec $!; disown';
const WATCHDOG = 'zmodload zsh/zselect; zselect -t $(( $2 * 100 )); [[ $(ps -o comm= -p $1) == */screencapture && $(ps -ww -o args= -p $1) == *"/${3:t}" ]] && kill -INT $1';

function recordStart(name) {
  if (!screenAccess()) throw new Error(REASONS.noScreenAccess);
  const state = readState(env('CLAUDE_CODE_SESSION_ID'));
  if (!state || !state.anken) throw new Error(REASONS.noAnken);
  return locked(() => startRecording(state, name));
}

function startRecording(state, name) {
  const rec = readRecording();
  if (rec && recording(rec.pid, rec.raw)) return { out: `「${rec.name}」を録画中です。新しい録画は始めていません。` };
  const saved = rec ? stopRecording().out + '\n' : '';
  const raw = `${CONFIG.state}/recording-${Date.now()}.mov`;
  const args = [WATCHDOG, CONFIG.recordLimitSec, RECORDER, '-v', ...CONFIG.recordArea, '-k', '-C', '-x', raw];
  const [pid, watchdogPid] = exec('/bin/zsh', '-c', LAUNCH, 'anken', ...args).out.split(' ').map(Number);
  writeJSON(recordingFile(), { pid, watchdogPid, anken: state.anken, name, raw, startedAt: new Date().toISOString() });
  delay(0.5);
  if (!recording(pid, raw)) {
    stopWatchdog(watchdogPid, pid);
    removeFile(raw);
    removeFile(recordingFile());
    throw new Error(REASONS.recordFailed);
  }
  return { out: `${saved}「${name}」の録画を始めました。` };
}

function recordStop() {
  return locked(stopRecording);
}

function locked(work) {
  makeDir(CONFIG.state);
  const lock = `${CONFIG.state}/record.lock`;
  if (!exists(lock)) $.NSData.data.writeToFileAtomically(lock, false);
  const handle = $.NSFileHandle.fileHandleForReadingAtPath(lock);
  if (handle.isNil()) throw new Error('ロックのファイルを開けません: ' + lock);
  ObjC.bindFunction('flock', ['int', ['int', 'int']]);
  if ($.flock(handle.fileDescriptor, LOCK_EX | LOCK_NB) !== 0) return { out: REASONS.recordBusy };
  try {
    return work();
  } finally {
    handle.closeFile;
  }
}

function stopRecording() {
  const rec = readRecording();
  if (!rec) return { out: '録画はしていません。' };
  if (recording(rec.pid, rec.raw)) {
    exec('/bin/kill', '-INT', rec.pid);
    for (let i = 0; recording(rec.pid, rec.raw); i++) {
      if (i === 600) throw new Error(REASONS.stillSaving);
      delay(0.1);
    }
  }
  stopWatchdog(rec.watchdogPid, rec.pid);
  if (!exists(rec.raw)) {
    removeFile(recordingFile());
    throw new Error(REASONS.noRaw);
  }
  const dir = `${CONFIG.root}/${rec.anken}/作業動画`;
  const converted = rec.raw.replace(/\.mov$/, '-1080.mov');
  const done = exec('/usr/bin/avconvert', '--preset', 'Preset1920x1080', '--source', rec.raw, '--output', converted, '--replace');
  if (done.status !== 0 || !exists(converted)) throw new Error(REASONS.convertFailed(done.out));
  makeDir(dir);
  const file = freeName(dir, rec.name);
  if (!$.NSFileManager.defaultManager.moveItemAtPathToPathError(converted, `${dir}/${file}`, null)) throw new Error('動画を置けません: ' + dir);
  removeFile(rec.raw);
  const parent = converted.replace(/\/[^/]+$/, '');
  listDir(parent).map(n => `${parent}/${n}`).filter(p => p.startsWith(converted + '.sb-')).forEach(removeFile);
  removeFile(recordingFile());
  return { out: `案件「${rec.anken}」に動画を保存しました: 作業動画/${file}` };
}

function freeName(dir, name) {
  for (let n = 1; ; n++) {
    const file = `${name}${n > 1 ? '_' + n : ''}.mov`;
    if (!exists(`${dir}/${file}`)) return file;
  }
}

function screenAccess() {
  if (CONFIG.screenAccess !== null) return CONFIG.screenAccess;
  ObjC.import('CoreGraphics');
  ObjC.bindFunction('CGPreflightScreenCaptureAccess', ['bool', []]);
  return $.CGPreflightScreenCaptureAccess();
}

function askScreenAccess() {
  if (screenAccess()) return '許可あり';
  if (CONFIG.screenAccess === null) {
    ObjC.bindFunction('CGRequestScreenCaptureAccess', ['bool', []]);
    $.CGRequestScreenCaptureAccess();
  } else {
    writeJSON(`${CONFIG.state}/screen-request.json`, { requested: true });
  }
  return REASONS.screenRequested;
}

function recording(pid, raw) {
  return /(^|\/)screencapture$/.test(exec('/bin/ps', '-o', 'comm=', '-p', pid).out) && exec('/bin/ps', '-ww', '-o', 'args=', '-p', pid).out.endsWith('/' + raw.split('/').pop());
}

function stopWatchdog(watchdogPid, pid) {
  if (exec('/bin/ps', '-ww', '-o', 'args=', '-p', watchdogPid).out.includes(`anken-watchdog ${pid} `)) exec('/bin/kill', watchdogPid);
}

function recordingFile() {
  return CONFIG.state + '/recording.json';
}

function readRecording() {
  return exists(recordingFile()) ? JSON.parse(readText(recordingFile())) : null;
}

function zip() {
  const { anken } = readState(env('CLAUDE_CODE_SESSION_ID')) || {};
  if (!anken) throw new Error(REASONS.noAnken);
  if (exists(recordingFile())) throw new Error(REASONS.recording);
  const dir = CONFIG.root + '/' + anken;
  if (!isRealDir(dir)) throw new Error(REASONS.noSuchAnken(anken));
  const files = filesIn(dir).filter(p => isRegular(dir + '/' + p) && FILES.some(f => f.pattern.test(p.normalize('NFC'))));
  if (!files.length) throw new Error(REASONS.nothingToZip);

  const d = new Date();
  const two = n => String(n).padStart(2, '0');
  const base = `${CONFIG.desktop}/${anken}_${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}_${two(d.getHours())}${two(d.getMinutes())}`;
  let out;
  const tmp = $.NSTemporaryDirectory().js + 'anken-zip-' + $.NSUUID.UUID.UUIDString.js;
  const fm = $.NSFileManager.defaultManager;
  makeDir(CONFIG.desktop);
  const parts = listDir(CONFIG.desktop).map(n => /^\.anken-(\d+)-[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}\.zip$/.exec(n)).filter(Boolean);
  const alive = parts.length ? runningPids() : null;
  for (const [n, pid] of parts) {
    if (alive && !alive.has(pid) && isRegular(`${CONFIG.desktop}/${n}`)) fm.removeItemAtPathError(`${CONFIG.desktop}/${n}`, null);
  }
  const part = `${CONFIG.desktop}/.anken-${$.NSProcessInfo.processInfo.processIdentifier}-${$.NSUUID.UUID.UUIDString.js}.zip`;
  try {
    for (const p of files) {
      const to = `${tmp}/${anken}/${p}`;
      makeDir(to.replace(/\/[^/]+$/, ''));
      if (!fm.linkItemAtPathToPathError(dir + '/' + p, to, null) && !fm.copyItemAtPathToPathError(dir + '/' + p, to, null)) throw new Error('写せません: ' + p);
    }
    mustExec('/usr/bin/ditto', '-c', '-k', '--norsrc', '--noextattr', '--keepParent', `${tmp}/${anken}`, part);
    out = claim(part, base);
  } finally {
    fm.removeItemAtPathError(tmp, null);
    fm.removeItemAtPathError(part, null);
  }
  mustExec(...CONFIG.reveal, out);

  const bytes = fm.attributesOfItemAtPathError(out, null).fileSize;
  const lines = [
    `引き継ぎ用の zip を作りました: ${out}`,
    'Finder で、この zip を選んだ状態で表示しました。',
    `大きさ: ${size(bytes)}`,
    `入れたファイル（${files.length}個）:`,
    ...files.map(p => `- ${p.normalize('NFC')}`).sort(),
  ];
  if (bytes > CONFIG.zipLimitBytes) lines.push('', `この zip は上限の ${size(CONFIG.zipLimitBytes)} を超えていて、Slack に1回では送れません。案件のフォルダ（${dir}）から、ファイルを何回かに分けて Slack にドラッグしてください。`);
  return { anken, out: lines.join('\n') };
}

function runningPids() {
  const task = $.NSTask.alloc.init;
  const pipe = $.NSPipe.pipe;
  task.executableURL = $.NSURL.fileURLWithPath('/bin/ps');
  task.arguments = $(['-A', '-o', 'pid=']);
  task.standardOutput = pipe;
  task.standardError = $.NSFileHandle.fileHandleWithNullDevice;
  if (!task.launchAndReturnError(null)) return null;
  const data = pipe.fileHandleForReading.readDataToEndOfFile;
  task.waitUntilExit;
  if (task.terminationReason !== $.NSTaskTerminationReasonExit || task.terminationStatus !== 0) return null;
  return new Set($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding).js.split(/\s+/).filter(Boolean));
}

function claim(file, base) {
  const fm = $.NSFileManager.defaultManager;
  for (let n = 1; n < 1000; n++) {
    const out = n === 1 ? base + '.zip' : `${base}_${n}.zip`;
    if (fm.linkItemAtPathToPathError(file, out, null)) return out;
    if (!exists(out) && renameExclusive(file, out)) return out;
  }
  throw new Error(REASONS.failed(base));
}

function renameExclusive(from, to) {
  ObjC.bindFunction('renamex_np', ['int', ['char *', 'char *', 'unsigned int']]);
  return $.renamex_np(from, to, 0x4) === 0;
}

function size(bytes) {
  if (bytes < 1024 ** 2) return `${Math.ceil(bytes / 1024)} KB`;
  if (bytes < 1024 ** 3) return `${(bytes / 1024 ** 2).toFixed(1)} MB`;
  return `${(bytes / 1024 ** 3).toFixed(2)} GB`;
}

function mustExec(path, ...args) {
  if (exec(path, ...args).status !== 0) throw new Error(REASONS.failed(path));
}

function filesIn(dir) {
  return ObjC.deepUnwrap($.NSFileManager.defaultManager.subpathsOfDirectoryAtPathError(dir, null))
    .filter(p => !p.split('/').some(c => c.startsWith('.')));
}

function setup() {
  const file = normalizePath(CONFIG.settings);
  const wanted = { autoMemoryEnabled: false, enableArtifact: false };
  let { seen, settings: basis } = readSettings(file);
  makeDir(CONFIG.root);
  makeDir(CONFIG.state + '/sessions');
  const done = wrote => {
    const lines = [`- 案件の置き場所: ${CONFIG.root}`, '- 自動メモリ: オフ', '- Artifact: オフ', `- 画面収録: ${askScreenAccess()}`];
    return { anken: null, out: [wrote ? '初回の設定をしました。' : '設定は、もう済んでいます。', ...lines].join('\n') };
  };
  if (Object.keys(wanted).every(k => basis[k] === wanted[k])) return done(false);
  const fm = $.NSFileManager.defaultManager;
  const work = `${file.replace(/\/[^/]*$/, '')}/.anken-${$.NSUUID.UUID.UUIDString.js}`;
  if (!fm.createDirectoryAtPathWithIntermediateDirectoriesAttributesError(work, true, $({ NSFilePosixPermissions: 0o700 }), null)) throw new Error('フォルダを作れません: ' + work);
  ObjC.bindFunction('renamex_np', ['int', ['char *', 'char *', 'unsigned int']]);
  ObjC.bindFunction('chmod', ['int', ['char *', 'unsigned short']]);
  let backup = null;
  try {
    for (let tries = 0; tries < 6; tries++) {
      const tmp = `${work}/${tries}.json`;
      const next = JSON.stringify(Object.assign(basis, wanted), null, 2) + '\n';
      if (!$(next).writeToFileAtomicallyEncodingError(tmp, false, $.NSUTF8StringEncoding, null)) break;
      const mode = fm.attributesOfItemAtPathError(file, null);
      if (!mode.isNil()) $.chmod(tmp, ObjC.unwrap(mode.objectForKey($.NSFilePosixPermissions)));
      const ours = snapshot(tmp);
      if ($.renamex_np(tmp, file, seen === null ? RENAME_EXCL : RENAME_SWAP) === 0 && seen !== null && !same(snapshot(tmp), seen)) {
        backup = putBack(tmp, file, ours);
        if (backup) break;
      }
      fm.removeItemAtPathError(tmp, null);
      ({ seen, settings: basis } = readSettings(file));
      if (Object.keys(wanted).every(k => basis[k] === wanted[k])) {
        if (normalizePath(CONFIG.settings) === file) return done(true);
        break;
      }
    }
  } finally {
    if (!backup) fm.removeItemAtPathError(work, null);
  }
  throw new Error(REASONS.settingsBusy(CONFIG.settings, backup));
}

function putBack(tmp, file, ours) {
  let live = ours;
  let out = snapshot(tmp);
  for (let n = 0; n < 6; n++) {
    if ($.renamex_np(tmp, file, RENAME_SWAP) !== 0) return tmp;
    const back = snapshot(tmp);
    if (same(back, live)) return null;
    [live, out] = [out, back];
  }
  return tmp;
}

function snapshot(path) {
  return { ino: inode(path), data: $.NSData.dataWithContentsOfFile(path) };
}

function inode(path) {
  const attrs = $.NSFileManager.defaultManager.attributesOfItemAtPathError(path, null);
  return attrs.isNil() ? null : ObjC.unwrap(attrs.objectForKey($.NSFileSystemFileNumber));
}

function readSettings(file) {
  const seen = snapshot(file);
  if (seen.ino === null) return { seen: null, settings: {} };
  const text = seen.data.isNil() ? $() : $.NSString.alloc.initWithDataEncoding(seen.data, $.NSUTF8StringEncoding);
  return { seen, settings: parseSettings(text.isNil() ? '' : text.js) };
}

function same(a, b) {
  return a.ino === b.ino && !a.data.isNil() && !b.data.isNil() && a.data.isEqualToData(b.data);
}

function parseSettings(text) {
  let settings;
  try {
    settings = JSON.parse(text);
  } catch (e) {}
  if (!settings || typeof settings !== 'object' || Array.isArray(settings)) throw new Error(REASONS.brokenSettings(CONFIG.settings));
  return settings;
}

function ankenNames() {
  return listDir(CONFIG.root).filter(n => !n.startsWith('.') && isRealDir(CONFIG.root + '/' + n)).map(n => n.normalize('NFC')).sort();
}

function validName(name = '') {
  const ok = name !== '' && !name.startsWith('.') && !/[/\\"'`$;&|\p{Cc}\p{Zl}\p{Zp}]|[^\P{Cf}\u200D]/u.test(name) && [...name.normalize('NFC')].length <= 40;
  return ok ? name.normalize('NFC') : null;
}

function stateFile(sessionId) {
  return typeof sessionId === 'string' && /^[\w-]+$/.test(sessionId) ? `${CONFIG.state}/sessions/${sessionId}.json` : null;
}

function readState(sessionId) {
  const file = stateFile(sessionId);
  if (!file) throw new Error('session_id がありません');
  return exists(file) ? JSON.parse(readText(file)) : null;
}

function writeJSON(file, value) {
  makeDir(file.replace(/\/[^/]+$/, ''));
  if (!$(JSON.stringify(value)).writeToFileAtomicallyEncodingError(file, true, $.NSUTF8StringEncoding, null)) throw new Error('書けません: ' + file);
}

function targets(path, cwd) {
  const abs = path.replace(/^~(?=\/|$)/, HOME);
  const parts = (abs.startsWith('/') ? abs : cwd + '/' + abs).split('/');
  const physical = resolve(parts);
  const folded = fold(parts);
  if (physical !== resolve(folded)) return null;
  const name = folded.pop();
  return name ? [physical, resolve(folded).replace(/\/$/, '') + '/' + name.normalize('NFC')] : [physical];
}

function normalizePath(path) {
  return resolve(path.replace(/^~(?=\/|$)/, HOME).split('/'));
}

function fold(parts) {
  const out = [];
  for (const c of parts.filter(c => c && c !== '.')) c === '..' ? out.pop() : out.push(c);
  return out;
}

function resolve(comps) {
  const todo = comps.filter(c => c && c !== '.');
  const parts = [];
  for (let hops = 0; todo.length;) {
    const c = todo.shift();
    if (c === '..') { parts.pop(); continue; }
    parts.push(c);
    const link = $.NSFileManager.defaultManager.destinationOfSymbolicLinkAtPathError('/' + parts.join('/'), null);
    if (link.isNil()) continue;
    if (++hops > 32) return null;
    parts.pop();
    if (link.js.startsWith('/')) parts.length = 0;
    todo.unshift(...link.js.split('/').filter(c => c && c !== '.'));
  }
  const rest = [];
  while (parts.length && !exists('/' + parts.join('/'))) rest.unshift(parts.pop());
  const head = $('/' + parts.join('/')).stringByResolvingSymlinksInPath.js.replace(/\/$/, '');
  return [head, ...rest].join('/').normalize('NFC') || '/';
}

function inside(path, dir) {
  return path === dir || path.startsWith(dir + '/');
}

function exists(path) {
  return $.NSFileManager.defaultManager.fileExistsAtPath(path);
}

function isDir(path) {
  const dir = Ref();
  return $.NSFileManager.defaultManager.fileExistsAtPathIsDirectory(path, dir) && dir[0];
}

function isRealDir(path) {
  const attrs = $.NSFileManager.defaultManager.attributesOfItemAtPathError(path, null);
  return !attrs.isNil() && attrs.fileType.js === $.NSFileTypeDirectory.js;
}

function isRegular(path) {
  const attrs = $.NSFileManager.defaultManager.attributesOfItemAtPathError(path, null);
  return !attrs.isNil() && attrs.fileType.js === $.NSFileTypeRegular.js;
}

function makeDir(path) {
  if (!$.NSFileManager.defaultManager.createDirectoryAtPathWithIntermediateDirectoriesAttributesError(path, true, $(), null)) throw new Error('フォルダを作れません: ' + path);
}

function removeFile(path) {
  $.NSFileManager.defaultManager.removeItemAtPathError(path, null);
}

function exec(path, ...args) {
  const task = $.NSTask.alloc.init;
  const pipe = $.NSPipe.pipe;
  task.executableURL = $.NSURL.fileURLWithPath(path);
  task.arguments = $(args.map(String));
  task.standardInput = $.NSFileHandle.fileHandleWithNullDevice;
  task.standardOutput = pipe;
  task.standardError = pipe;
  if (!task.launchAndReturnError(null)) throw new Error('起動できません: ' + path);
  const data = pipe.fileHandleForReading.readDataToEndOfFile;
  task.waitUntilExit;
  return { status: task.terminationStatus, out: $.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding).js.trim() };
}

function listDir(path) {
  const names = $.NSFileManager.defaultManager.contentsOfDirectoryAtPathError(path, null);
  return names.isNil() ? [] : ObjC.deepUnwrap(names);
}

function run(argv) {
  const [cmd, ...args] = argv;
  if (cmd === 'hook') {
    const out = HOOKS[args[0]]();
    return out ? JSON.stringify({ hookSpecificOutput: out }) : undefined;
  }
  try {
    return runVerb(cmd, args);
  } catch (e) {
    $.NSFileHandle.fileHandleWithStandardError.writeData($(e.message + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
    $.exit(1);
  }
}

function runVerb(cmd, args) {
  const verb = Object.hasOwn(VERBS, cmd) && VERBS[cmd];
  if (!verb) throw new Error(REASONS.noVerb(cmd));
  const file = stateFile(env('CLAUDE_CODE_SESSION_ID'));
  if (!file) throw new Error(REASONS.noSession);
  const name = verb.name && validName(args[0]);
  if (verb.name && !name) throw new Error(REASONS.badName);
  const result = verb.run(name);
  if (!('anken' in result)) return result.out;
  try {
    writeJSON(file, { anken: result.anken });
  } catch (e) {
    if (result.undo) result.undo();
    throw e;
  }
  return result.out;
}

function fileList() {
  return ['', '## 案件フォルダに置けるファイル', ...FILES.map(f => `- ${f.label}${f.note ? `（${f.note}）` : ''}`)];
}

function env(name) {
  return ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey(name));
}

function readText(path) {
  const s = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
  if (s.isNil()) throw new Error('読めません: ' + path);
  return s.js;
}

function readStdin() {
  const data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
  return $.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding).js;
}
