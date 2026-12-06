// The thin driver over checks/transcript.mjs, as checks/lib-driver.mjs is over core/lib.mjs:
//   node transcript-driver.mjs <transcript> <consumer>
// prints the read, rule and model lines; on a model the environment did not ask for, prints why
// on stderr and exits 1.

import { readFileSync } from 'node:fs'
import { judgeModels, parseTranscript } from './transcript.mjs'

const [transcript, consumer] = process.argv.slice(2)
const lines = parseTranscript(readFileSync(transcript, 'utf8'), consumer)
for (const line of lines) console.log(line)

const models = lines.filter((line) => line.startsWith('model ')).map((line) => line.slice('model '.length))
const verdict = judgeModels(models, process.env.ANTHROPIC_BASE_URL, process.env.ANTHROPIC_MODEL)
if (!verdict.ok) {
  console.error(verdict.message)
  process.exit(1)
}
