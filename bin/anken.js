ObjC.import('Foundation');

const HOME = $.NSHomeDirectory().js;
const PLUGIN = ObjC.unwrap($.NSProcessInfo.processInfo.arguments.objectAtIndex(3)).replace(/\/bin\/anken\.js$/, '');

const CONFIG = (() => {
  const file = env('ANKEN_CONFIG');
  const c = Object.assign({
    root: HOME + '/Documents/案件',
    desktop: HOME + '/Desktop',
    recordLimitSec: 30 * 60,
    zipLimitBytes: 1024 ** 3,
    recordArea: ['-D', '1'],
    screenAccess: null,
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
};

const VERBS = {};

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
  if (TOOLS[tool_name] !== 'path') return null;
  const paths = targets(tool_input.file_path || tool_input.notebook_path, cwd);
  if (!paths) return deny(REASONS.unclearPath);
  const state = readState(session_id);
  const verdicts = paths.map(path => judgePath(tool_name, path, state));
  return verdicts.find(v => v && v !== ALLOW) || (verdicts.includes(null) ? null : ALLOW);
}

function judgePath(tool_name, path, state) {
  const root = normalizePath(CONFIG.root);
  const dir = state && state.anken && root + '/' + state.anken.normalize('NFC');
  if (tool_name === 'Read') {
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

function readState(sessionId) {
  if (typeof sessionId !== 'string' || !/^[\w-]+$/.test(sessionId)) throw new Error('session_id がありません');
  const file = `${CONFIG.state}/sessions/${sessionId}.json`;
  return exists(file) ? JSON.parse(readText(file)) : null;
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
  if (!VERBS[cmd]) throw new Error('この操作はありません: ' + cmd);
  return VERBS[cmd](...args);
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
