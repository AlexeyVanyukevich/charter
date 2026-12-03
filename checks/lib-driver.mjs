// Runs one function of core/lib.mjs as checks/50-lib.sh runs the same function of core/lib.sh,
// so each case is one case for both forms:
//
//   node lib-driver.mjs <function> [args…]
//
// The function is named as lib.sh names it. Its answer becomes the status lib.sh's would give:
// need_env's "created" is 1, die is die's own 1, the rest 0. After it, CALL_PRINT's variables
// are printed, each followed by `|`, an unset one as `unset`, and CALL_AFTER prints `after`:
// what a ./run's next line would do, so a stop is seen to stop.

import * as lib from '../core/lib.mjs'

const [name, ...args] = process.argv.slice(2)
const calls = {
  step: () => lib.step(args[0]),
  ok: () => lib.ok(args[0]),
  note: () => lib.note(args[0]),
  die: () => lib.die(...args),
  load_env_file: () => lib.loadEnvFile(),
  need_env: () => (lib.needEnv() ? 1 : 0),
  need_docker: () => lib.needDocker(),
  need_node: () => lib.needNode(),
  need_deps: () => lib.needDeps(),
  need_plugins: () => lib.needPlugins(),
  need_hooks: () => lib.needHooks(),
  with_github_token: () => lib.withGithubToken(args[0], args.slice(1)),
}
const call = calls[name]
if (call === undefined) {
  console.error(`lib-driver: no function ${name}`)
  process.exit(2)
}
const status = call() ?? 0
if (process.env.CALL_PRINT)
  for (const variable of process.env.CALL_PRINT.split(' ')) process.stdout.write(`${process.env[variable] ?? 'unset'}|`)
if (process.env.CALL_AFTER) process.stdout.write('after\n')
process.exit(status)
