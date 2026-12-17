// A TypeScript ./run's view of the core: what importing charter/core/lib gives it. Compiled, never
// run.
import * as core from 'charter/core/lib'

// Every export, one added later included, with no list to keep: a constant's type, and a function's
// return and each parameter, optional ones too, must not be any.
type IsAny<T> = 0 extends 1 & T ? true : false
type HasAny<T> =
  IsAny<T> extends true
    ? true
    : T extends (...args: infer P) => infer R
      ? IsAny<R> extends true
        ? true
        : true extends { [K in keyof P]-?: IsAny<P[K]> }[number]
          ? true
          : false
      : false
type Core = typeof core
type WithAny = { [K in keyof Core]: HasAny<Core[K]> extends true ? K : never }[keyof Core]
// The error names each export with an any in its type.
export const noAny: [WithAny] extends [never] ? true : WithAny = true

// The calls the README shows, by the types they promise.
export function frame(): number {
  core.needNode()
  core.needDeps()
  core.needPlugins()
  core.needHooks()
  core.loadEnvFile()
  const created: boolean = core.needEnv()
  if (created) core.note('Created .env')
  const git: string | null = core.findProgram('git')
  if (git === null) core.die('git is not on PATH.', 'Install git, then run this again.')
  const answer = core.ask('git', ['status', '--short'])
  const status: number | null = answer === null ? null : answer.status
  const text: string = answer === null ? '' : answer.stdout + answer.stderr
  core.step(`git said ${status ?? 'nothing'}: ${text}`)
  const server: { file: string; args: string[]; viaCmd: boolean } | null = core.startOf('npm', ['run', 'dev'])
  if (server !== null) core.ok(`${core.GREEN}${server.file}${core.OFF}`)
  core.withGithubToken('npm', ['install'])
  // @ts-expect-error step takes a string
  core.step(1)
  return core.run('npm', ['test'])
}
