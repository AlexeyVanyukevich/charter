// How a session's transcript is read, as data: parse rows (transcript → read, rule and model
// lines) and verdict rows (models and environment → pass or fail). Run by checks/40-rules.sh,
// outside the live session, so they run where `claude` is absent.

import { judgeModels, parseTranscript } from './transcript.mjs'

let failed = 0
const check = (name, actual, expected) => {
  const a = JSON.stringify(actual)
  const e = JSON.stringify(expected)
  if (a !== e) {
    console.log(`  ✗ ${name}: got ${a}, wanted ${e}`)
    failed += 1
  }
}

const read = (file) => ({ type: 'assistant', message: { content: [{ type: 'tool_use', name: 'Read', input: { file_path: file } }] } })
const answer = (model) => ({ type: 'assistant', message: { model, content: [{ type: 'text', text: 'hi' }] } })
const rule = (path) => ({ type: 'attachment', attachment: { type: 'nested_memory', path } })

/** @type {{ name: string, consumer: string, entries: unknown[], junk?: boolean, lines: string[] }[]} */
const PARSE_ROWS = [
  {
    name: 'a read and a rule, with a consumer given as C:/…',
    consumer: 'C:/Users/me/app',
    entries: [read('C:/Users/me/app/scripts/seed.ts'), rule('C:/Users/me/app/.claude/rules/charter/backend/http.md')],
    lines: ['read scripts/seed.ts', 'rule backend/http.md'],
  },
  {
    name: 'a file named as C:\\…',
    consumer: 'C:/Users/me/app',
    entries: [read('C:\\Users\\me\\app\\scripts\\seed.ts'), rule('C:\\Users\\me\\app\\.claude\\rules\\charter\\backend\\http.md')],
    lines: ['read scripts/seed.ts', 'rule backend/http.md'],
  },
  {
    name: 'a file named as /c/…',
    consumer: 'C:/Users/me/app',
    entries: [read('/c/Users/me/app/scripts/seed.ts'), rule('/c/Users/me/app/.claude/rules/charter/backend/http.md')],
    lines: ['read scripts/seed.ts', 'rule backend/http.md'],
  },
  {
    name: 'a file outside the consumer keeps its path, and a rule outside the rules is left out',
    consumer: '/tmp/app',
    entries: [read('/etc/hosts'), rule('/tmp/app/CLAUDE.md')],
    lines: ['read /etc/hosts'],
  },
  {
    name: 'a line that is not JSON is skipped',
    consumer: '/tmp/app',
    entries: [read('/tmp/app/a.ts')],
    junk: true,
    lines: ['read a.ts'],
  },
  { name: 'one model', consumer: '/tmp/app', entries: [answer('glm-4.6')], lines: ['model glm-4.6'] },
  {
    name: 'two distinct models, in the order first seen, and a repeat once',
    consumer: '/tmp/app',
    entries: [answer('b-model'), answer('a-model'), answer('b-model')],
    lines: ['model b-model', 'model a-model'],
  },
  {
    name: '<synthetic> beside a real model',
    consumer: '/tmp/app',
    entries: [answer('<synthetic>'), answer('glm-4.6')],
    lines: ['model glm-4.6'],
  },
  {
    name: 'no assistant entry with a model',
    consumer: '/tmp/app',
    entries: [{ type: 'assistant', message: { content: [] } }, { type: 'user', message: { model: 'x' } }],
    lines: [],
  },
]

for (const row of PARSE_ROWS) {
  const text = [...row.entries.map((e) => JSON.stringify(e)), ...(row.junk ? ['not json', ''] : [])].join('\n')
  check(`parse: ${row.name}`, parseTranscript(text, row.consumer), row.lines)
}

/** @type {{ name: string, models: string[], baseUrl?: string, model?: string, ok: boolean, says?: string[] }[]} */
const VERDICT_ROWS = [
  { name: 'both variables unset', models: ['claude-opus-4-1-20250805'], ok: true },
  { name: 'both unset, no model', models: [], ok: true },
  { name: 'ANTHROPIC_MODEL set, base URL unset, model differs', models: ['claude-opus-4-1-20250805'], model: 'opus', ok: true },
  { name: 'base URL set, ANTHROPIC_MODEL unset', models: ['glm-4.6'], baseUrl: 'https://x.example', ok: true },
  { name: 'base URL set, ANTHROPIC_MODEL empty', models: ['glm-4.6'], baseUrl: 'https://x.example', model: '', ok: true },
  { name: 'both set, a matching model', models: ['glm-4.6'], baseUrl: 'https://x.example', model: 'glm-4.6', ok: true },
  {
    name: 'both set, a mismatched model',
    models: ['other'],
    baseUrl: 'https://x.example',
    model: 'glm-4.6',
    ok: false,
    says: ['glm-4.6', 'other'],
  },
  { name: 'both set, no model in the transcript', models: [], baseUrl: 'https://x.example', model: 'glm-4.6', ok: false, says: ['glm-4.6', 'no model'] },
  {
    name: 'both set, the wanted model plus another',
    models: ['glm-4.6', 'other'],
    baseUrl: 'https://x.example',
    model: 'glm-4.6',
    ok: false,
    says: ['glm-4.6', 'glm-4.6, other'],
  },
]

for (const row of VERDICT_ROWS) {
  const got = judgeModels(row.models, row.baseUrl, row.model)
  check(`verdict: ${row.name}`, got?.ok, row.ok)
  for (const word of row.says ?? []) check(`verdict: ${row.name}, message names ${word}`, String(got?.message ?? '').includes(word), true)
}

if (failed > 0) process.exit(1)
console.log(`  ✓ ${PARSE_ROWS.length} transcript parse rows and ${VERDICT_ROWS.length} model verdict rows hold`)
