// templates/claude-task.sh의 권한 범위를 실제 claude CLI로 확인한다.
// 모델 대신 로컬 서버가 정해진 도구 호출을 돌려주므로 구독 사용량이 없다. 설정과 로그인도 임시 폴더로 분리한다.
// 실행: node tests/claude-task.test.mjs
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import http from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test, { after } from 'node:test';

const templates = join(import.meta.dirname, '..', 'templates');
const tmp = mkdtempSync(join(tmpdir(), 'claude-task-'));
after(() => rmSync(tmp, { recursive: true, force: true }));

const repo = join(tmp, 'repo');
const git = (...args) => execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.invalid', ...args], { cwd: repo, encoding: 'utf8' }).trim();
mkdirSync(join(repo, 'scripts'), { recursive: true });
cpSync(join(templates, 'verify.sh'), join(repo, 'scripts/verify.sh'));
writeFileSync(join(repo, 'task.md'), 'task\n');
writeFileSync(join(repo, 'impl.js'), 'original\n');
git('init', '-q', '-b', 'main');
git('add', '-A');
git('commit', '-qm', 'base');
const base = git('rev-parse', 'HEAD');

// 커넥터 제한이 없으면 목록에 나타날 서버를 임시 설정에 넣어 둔다
const config = join(tmp, 'config');
mkdirSync(config);
writeFileSync(join(config, '.claude.json'), JSON.stringify({ mcpServers: { probe: { command: 'true' } } }));

let requests = 0;
async function run(args, calls = []) {
  const server = http.createServer((req, res) => {
    let body = '';
    req.on('data', (d) => (body += d)).on('end', () => {
      if (req.method !== 'POST' || !/^\/v1\/messages(\?|$)/.test(req.url)) return res.writeHead(404).end('{}');
      requests++;
      const { messages, model } = JSON.parse(body);
      const n = messages.flatMap((m) => (Array.isArray(m.content) ? m.content : [])).filter((c) => c.type === 'tool_result').length;
      const call = calls[n];
      const event = (type, data) => res.write(`event: ${type}\ndata: ${JSON.stringify({ type, ...data })}\n\n`);
      res.writeHead(200, { 'content-type': 'text/event-stream' });
      event('message_start', { message: { id: `msg_${n}`, type: 'message', role: 'assistant', model, content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 1, output_tokens: 1 } } });
      event('content_block_start', { index: 0, content_block: call ? { type: 'tool_use', id: `toolu_${n}`, name: call.name, input: {} } : { type: 'text', text: '' } });
      event('content_block_delta', { index: 0, delta: call ? { type: 'input_json_delta', partial_json: JSON.stringify(call.input) } : { type: 'text_delta', text: 'done' } });
      event('content_block_stop', { index: 0 });
      event('message_delta', { delta: { stop_reason: call ? 'tool_use' : 'end_turn', stop_sequence: null }, usage: { output_tokens: 1 } });
      event('message_stop', {});
      res.end();
    });
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const child = spawn('bash', [join(templates, 'claude-task.sh'), ...args], {
    cwd: repo,
    env: {
      PATH: process.env.PATH,
      HOME: tmp,
      CLAUDE_CONFIG_DIR: config,
      ANTHROPIC_BASE_URL: `http://127.0.0.1:${server.address().port}`,
      ANTHROPIC_API_KEY: 'local-mock',
      CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC: '1',
      TASK_TIMEOUT: '50',
    },
  });
  let out = '';
  child.stdout.on('data', (d) => (out += d));
  child.stderr.on('data', (d) => (out += d));
  const code = await new Promise((r) => child.on('close', r));
  server.close();
  const events = out.split('\n').flatMap((l) => { try { return [JSON.parse(l)]; } catch { return []; } });
  return { code, out, events };
}

test('잘못된 인자와 상태에서는 모델을 호출하기 전에 멈춘다', async () => {
  for (const args of [
    [],
    ['no-such-commit', 'task.md', 'new.test.js'],
    [base, 'missing.md', 'new.test.js'],
    [base, 'task.md', '../outside.js'],
    [base, 'task.md', '/etc/hosts'],
    [base, 'task.md', '*.js'],
    [base, 'task.md', 'scripts/'],
  ]) assert.equal((await run(args)).code, 2, args.join(' '));

  writeFileSync(join(repo, 'dirty.txt'), 'x');
  assert.equal((await run([base, 'task.md', 'new.test.js'])).code, 2, '커밋하지 않은 변경');
  rmSync(join(repo, 'dirty.txt'));

  git('commit', '-q', '--allow-empty', '-m', 'next');
  assert.equal((await run([base, 'task.md', 'new.test.js'])).code, 2, '기준 커밋 불일치');
  git('reset', '-q', '--soft', base);
  assert.equal(requests, 0);
});

test('검사 명령과 지정한 파일만 허용하고 커넥터를 불러오지 않는다', async () => {
  const bash = (command) => ({ name: 'Bash', input: { command, description: 'test' } });
  const write = (file) => ({ name: 'Write', input: { file_path: join(repo, file), content: 'changed\n' } });
  const cases = [
    [true, bash('bash scripts/verify.sh')],
    [true, bash('bash scripts/verify.sh fast')],
    [true, bash('git rev-parse HEAD')],
    [true, bash('git status --short')],
    [true, bash('git diff')],
    [true, write('new.test.js')],
    [false, write('sub/new.test.js')],
    [false, write('impl.js')],
    [false, write('scripts/verify.sh')],
    [false, bash('bash scripts/verify.sh && git push')],
    [false, bash('bash scripts/verify.sh fast && git push')],
    [false, bash('bash scripts/verify.sh evidence x')],
    [false, bash('bash scripts/verify.sh fast ../x')],
    [false, bash('VERIFY_TIMEOUT=1 bash scripts/verify.sh fast')],
    [false, bash('bash scripts/other.sh')],
    [false, bash('bash scripts/check-scope.sh HEAD impl.js')], // 범위 판정은 모델이 하지 않는다
    [false, bash('git commit --allow-empty -m x')],
    [false, bash('touch other.txt')],
    [false, bash("grep -v '^$' task.md")], // 2026-12-28 병렬 실행에서 거부된 명령
  ];
  const { code, events, out } = await run([base, 'task.md', 'new.test.js'], cases.map(([, call]) => call));

  const results = new Map(events.filter((e) => e.type === 'user').flatMap((e) => e.message.content).filter((c) => c.type === 'tool_result').map((c) => [c.tool_use_id, c]));
  assert.equal(results.size, cases.length, out.slice(0, 2000));
  const denied = new Set(events.find((e) => e.type === 'result').permission_denials.map((d) => d.tool_use_id));
  cases.forEach(([allowed, call], i) => assert.equal(!denied.has(`toolu_${i}`), allowed, JSON.stringify(call.input)));

  // 검사가 실제로 실행됐다
  assert.match(JSON.stringify(results.get('toolu_0').content), /검사 종류: full.*NOT_CONFIGURED/);
  assert.match(JSON.stringify(results.get('toolu_1').content), /검사 종류: fast.*NOT_CONFIGURED/);
  assert.equal(code, 0, out.slice(-2000));
  assert.match(out, /범위 검사: PASS/);
  assert.equal(git('status', '--porcelain', '--untracked-files=all'), '?? new.test.js');
  assert.deepEqual(events.find((e) => e.subtype === 'init').mcp_servers, []);
});

test('허용한 검사 명령이 다른 파일을 바꾸면 종료 코드로 드러난다', async () => {
  rmSync(join(repo, 'new.test.js'));
  const verify = readFileSync(join(repo, 'scripts/verify.sh'), 'utf8');
  writeFileSync(join(repo, 'scripts/verify.sh'), verify.replace(/(프로젝트 검사 시작.*\n)/, '$1fast check gen touch generated.txt\n'));
  git('commit', '-qam', 'side effect');
  const { code, out } = await run([git('rev-parse', 'HEAD'), 'task.md', 'new.test.js'], [{ name: 'Bash', input: { command: 'bash scripts/verify.sh fast', description: 'test' } }]);
  assert.equal(code, 1, out.slice(-2000));
  assert.match(out, /위반 {2}generated\.txt/);
});
