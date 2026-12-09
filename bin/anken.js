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

const FILES = [];

const VERBS = {};

const REASONS = {
  crash: '安全の確認でエラーが起きたため、この操作を止めました。もう一度試しても止まる場合は、管理者に伝えてください。',
};

const HOOKS = {
  'session-start': () => ({
    hookEventName: 'SessionStart',
    additionalContext: [readText(PLUGIN + '/prompts/role.md'), ...fileList()].join('\n'),
  }),
  'pre-tool-use': () => {
    try {
      JSON.parse(readStdin());
      return null;
    } catch (e) {
      return { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: REASONS.crash };
    }
  },
};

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
  return FILES.length ? ['', '## 案件フォルダに置けるファイル', ...FILES.map(f => '- ' + f.label)] : [];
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
