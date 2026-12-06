// What a live session's transcript shows, and whether its model is the one asked for. Pure:
// text and values in, lines and a verdict out. checks/transcript-driver.mjs reads the file and
// the environment; checks/transcript-cases.mjs holds the rows.

// On Windows Git Bash hands node the consumer as C:/…, and a session names a file as C:\…, or
// now and then as /c/…; each is brought to C:/… before comparing.
const slashed = (path) => path.replaceAll('\\', '/').replace(/^\/([a-z])\//i, '$1:/').replace(/^[a-z]:/, (drive) => drive.toUpperCase())
const within = (path, dir) => (slashed(path).startsWith(`${slashed(dir)}/`) ? slashed(path).slice(slashed(dir).length + 1) : null)

/**
 * `read <file>` for each Read, `rule <file>` for each path rule loaded, and `model <name>` for
 * each distinct model that answered, in the order first seen. `<synthetic>` is Claude Code's own
 * entry, not a model's, and is left out.
 * @param {string} text a transcript, one JSON entry per line
 * @param {string} consumer the consumer's path
 * @returns {string[]}
 */
export const parseTranscript = (text, consumer) => {
  const lines = []
  const models = []
  for (const line of text.split('\n')) {
    let entry
    try {
      entry = JSON.parse(line)
    } catch {
      continue
    }
    for (const part of entry?.type === 'assistant' ? (entry.message?.content ?? []) : [])
      if (part?.type === 'tool_use' && part.name === 'Read') lines.push(`read ${within(part.input?.file_path ?? '', consumer) ?? part.input?.file_path}`)
    const rule = entry?.type === 'attachment' && entry.attachment?.type === 'nested_memory' ? within(entry.attachment.path ?? '', `${consumer}/.claude/rules/charter`) : null
    if (rule) lines.push(`rule ${rule}`)
    const model = entry?.type === 'assistant' ? entry.message?.model : undefined
    if (typeof model === 'string' && model !== '' && model !== '<synthetic>' && !models.includes(model)) models.push(model)
  }
  return [...lines, ...models.map((model) => `model ${model}`)]
}

/**
 * Passes unless both variables are non-empty; then every model seen must equal `model` exactly.
 * @param {string[]} seen the models a transcript shows
 * @param {string | undefined} baseUrl ANTHROPIC_BASE_URL
 * @param {string | undefined} model ANTHROPIC_MODEL
 * @returns {{ ok: boolean, message: string }}
 */
export const judgeModels = (seen, baseUrl, model) => {
  if (!baseUrl || !model) return { ok: true, message: '' }
  if (seen.length === 0) return { ok: false, message: `wanted model ${model} (ANTHROPIC_MODEL), but the transcript shows no model` }
  if (seen.every((name) => name === model)) return { ok: true, message: '' }
  return { ok: false, message: `wanted model ${model} (ANTHROPIC_MODEL), but the session answered on ${seen.join(', ')}` }
}
