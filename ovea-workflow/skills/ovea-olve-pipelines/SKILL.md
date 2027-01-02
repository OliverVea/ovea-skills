---
name: ovea-olve-pipelines
description: How an agent works with Olve.Pipelines, Oliver's homelab GitOps CD service — driving it with the `pl` CLI, waiting for deploys, profiles and login, changing a pipeline safely. Use when the repo has `.pipelines/`, when the user names Olve.Pipelines, or before running any `pl` command. For a generic "pipeline" / "deploy" / "CI" request, check the repo for `.pipelines/` first. Without it (GitHub Actions in `.github/workflows/`, a data pipeline, a Claude Code workflow) this skill does not apply. Points to the instance's /docs for reference; this skill is the agent playbook.
---

# Olve.Pipelines — agent playbook

Olve.Pipelines builds and deploys Oliver's repos: each step runs as a Kubernetes Job, defined in
the repo it deploys. This skill is **how to act**; the reference (SDK, triggers, steps, runs,
troubleshooting) is served by each instance at **`/docs`** (agent index: `/llms.txt`). Read those
instead of guessing or reading the service source.

## Recognize it

A repo's pipeline is the **`.pipelines/`** package: `main` in its `package.json` names the entry point, and the other file names
are the repo's own. It is
a typed TypeScript pipeline on the SDK `@olivervea/pipelines`.

In Oliver's repos "pipeline" means an Olve.Pipelines pipeline, not GitHub Actions.

## Instances

| Instance | URL (Tailscale) | Profile convention |
|---|---|---|
| prod | `https://pipelines-private.ovea.pro` | `default` |
| beta | `https://pipelines-beta.ovea.pro` | `beta` |

The web UI is at each URL.

## Rules

1. **Use the `pl` CLI for everything.** Not `curl`, not the HTTP API, not `kubectl`: `pl` handles
   auth, naming (pipelines by name, runs as `<pipeline>#<run>`, steps as `#<run>/<step>`) and the
   API's details. `pl help`, `pl <noun> --help`. If `pl` is missing or `pl wait` / `pl profile`
   are unknown commands (an old `pl`), install the current one from prod, which serves
   the `pl` it was deployed with:
   ```sh
   curl -fsSL https://pipelines-private.ovea.pro/install.sh | sh        # Linux → ~/.local/bin/pl
   irm https://pipelines-private.ovea.pro/install.ps1 | iex             # Windows
   pl --version && pl profile list                                         # then rule 2 if not logged in
   ```
   It replaces `~/.local/bin/pl`. A `pl` that has `pl update` updates itself (and the `olve` beside
   it) from its profile's instance instead; `olve update --all` updates every Olve CLI on the machine
   (pl, vr, wkvm), one line each.
2. **The user logs in, not you.** Login is interactive OIDC against the instance's own Dex
   (`<instance>/dex`, which sends the user on to GitHub; only allow-listed accounts get in): a
   browser flow by default, or with `--device` a device flow that prints a URL (and QR code) to
   approve. There are no machine tokens. Never handle tokens.
   Every instance needs a session, reads included. Check
   `pl profile list`, and if the profile isn't logged in, ask the user to run it with the `!`
   prefix and `--device` so the link lands in the session:
   `! pl login --device --api-url https://pipelines-private.ovea.pro` and
   `! pl login --device --profile beta --api-url https://pipelines-beta.ovea.pro`.
   A profile that logged in before remembers its instance (`! pl login --profile beta`); only an instance
   on its own bundled Dex also remembers the flow, so on the central Dex pass `--device` again.
   Tokens refresh themselves; expect to ask again only when a refresh fails.
   An instance on the central Dex (`https://auth.ovea.pro/dex`) signs in through the shared Olve session
   (`olve`, installed beside `pl`): `pl login` records it and, when the session doesn't cover it yet,
   signs in itself, so `! pl login --device` is still all the user runs; `olve status` shows what it covers.
3. **Pick the instance with a profile.** `--profile <name>` goes **after** the command
   (`pl pipeline list --profile beta`), or set `PIPELINES_PROFILE` for a shell. No flag means
   `default`. Don't edit `~/.pl`.
4. **Wait with `pl wait`, never with hand-rolled poll loops.** It re-checks on the instance's live
   events, exits 0 (succeeded), 1 (failed or can no longer happen), 2 (usage error), 3 (a step
   waits for a person's input: tell the user, with the address it printed; callback and poll
   inputs answer themselves and don't stop the wait), 4 (the run is held at a blocked step, or paused
   and stopped at a stage barrier: tell the user; wait again after an unblock or unpause) or 124 (`--timeout`), prints the result on stdout and progress on stderr. A superseded run is followed
   to the run that superseded it (`--no-follow` to stop there). Run it as a background task and act on the exit
   code:
   ```sh
   pl wait push "<pipeline>" <sha> --until finished --timeout 60m   # the run of a pushed commit
   addr=$(pl wait push "<pipeline>" <sha>)                          # just its address
   pl wait run "<pipeline>#<run>/<step>" --timeout 30m              # one step: its latest attempt, also a rerun in an ended run
   pl wait reconcile "<pipeline>" <sha>                             # a pipeline-definition commit applied
   pl wait ci "<pipeline>" <pr> --timeout 30m                       # CI of a pull request's current head
   pl wait ci "<pipeline>" <pr> --queue                             # its merge-queue entry: merged or removed
   ```
5. **Know what a push does before you push.** The pipeline's `onPush` in `.pipelines/`
   decides it (e.g. some pipelines deploy beta, smoke-test, then **prod** on every push). Runs
   flow on concurrently: an older run keeps going while newer ones build behind it; only where two
   runs' attempts of the same step are both waiting does the newer win (the older run is then
   `Superseded`). Still batch related commits rather than pushing one by one.
6. **Confirm before prod-affecting actions** (`pl trigger` with a prod input, `pl run continue`
   to promote, `pl step unblock`, `pl pipeline switch`, `pl pipeline disable|enable`, deleting
   secrets or pipelines) unless the
   user asked for exactly that.
7. **Changing a pipeline** = edit `.pipelines/` and push; the shape is git-owned (no API changes
   it). Before pushing: `pl dev describe` (and `pl dev validate`) in the repo; `pl dev` needs Bun and
   runs the SDK the pipeline's `package.json` pins, so `bun install` in `.pipelines/` first. Every step needs a
   `description` (may be `""`). Use a library step (`steps.*`) where one fits; a step only this
   pipeline needs is `implement(step({ … }), fn)`, imported and staged like any value; one several repos need is a reusable
   step (`/docs/pipeline-reference.md#reusable-steps`), not a copy. A deploy step links to what it
   deployed: `link` on its deploy target in the config, or `ctx.link(url, label?)` in a custom
   handler (SDK 2.0.0-beta.27 or later; `pl run get` shows it as `→ <url>`). A step that hands work
   to another system and waits for its answer (a review tool such as Olve.Regression) is **one
   step**: an `external(M, { from: [callback()] })` input, and a `preflight` passed to `implement`
   that submits the work with `ctx.inputUrl(step, "<input>")` and `ctx.link`s it (SDK
   2.0.0-beta.35 or later); or `link: { input, path, label }` on the external input to link a value
   one of the step's inputs already holds (2.0.0-beta.33). See `/docs/pipeline-reference.md`
   (external inputs). Name the stages you deploy from: `.stage({ systemName: 'beta', displayName:
   'Beta' }, deployBeta, smokeBeta)` (the plain `.stage(a, b)` form stays). `systemName` is a slug,
   unique in the pipeline except across the cases of one `select` (each beta target's stage can be
   `beta`); `displayName` is for people. `pl` and the UI show them (`Beta (beta)`); they need SDK
   2.0.0-beta.63 or later, and an instance older than stage names rejects the fields at reconcile.
   A step can run in an image built earlier in the run: `image: fromInput("build")` with a
   required `PushedImage` input (`steps.imageBuild({ …, push: true })`), pulled by digest; a private
   registry needs `imagePull: { "<host>": { username, password: SECRET } }` on the pipeline (SDK
   2.0.0-beta.75 or later). Don't keep a hand-pinned image or a manual "update the image" step for that.
   `pl dev run <step> --docker` runs it in the image its input names; `--image <ref>` overrides.
   Steps have no `env`; delete one where you find it. After pushing, `pl wait reconcile` the commit; a failed reconcile
   holds all runs of the pipeline until fixed, and shows in `pl binding status <pipeline>`.
   Reconcile checks the pipeline with the server code the instance is running, so a pipeline can't
   use an SDK feature that needs a newer server than the instance has. For Olve.Pipelines itself:
   **push the server change on its own, let it reach prod, then push the pipeline change that
   needs it.** If a reconcile is already stuck that way, deploy the commit with the active
   version (`pl trigger "<pipeline>" --field sha=<sha> …`, a prod action: confirm first), then
   `pl binding reconcile "<pipeline>"`. After a server change in how manifests are read (a new
   manifest field, a validator rule), `pl binding reconcile "<pipeline>" --rebuild` reconciles the
   applied commit again; the version changes only if the manifest does.
8. **Report the run with every change.** When you tell the user about a change that a push
   deploys, name the run that carries it and where it is: `pl wait push "<pipeline>" <sha>` prints
   `<pipeline>#<run>`; say e.g. "`Olve.Pipelines v2#36` (running)" or "#36, green through prod".
   A newer push's run may be the one that carries your commit; say which.

## Reading state

```sh
pl pipeline list                               # health (Disabled: why, by whom, until when), last run, active version, blocked steps
pl run list "<pipeline>"                       # newest first
pl run get "<pipeline>#<run>"                  # stages (named ones as `stage 5 · Beta (beta)`), each step's status and reason
pl rollback "<pipeline>" --until-stage <stage>            # the builds a rollback could deploy there; reads only
pl rollback "<pipeline>" --until-stage <stage> --build <run> --dry-run   # what each step from the stage on does (reused, runs again, its rollback action, first run; which publish) and the builds it pauses; reads only
pl step logs "<pipeline>#<run>/<step>"         # the real error; --follow while running
pl step output "<pipeline>#<run>/<step>"       # typed output; pl step files / pl step file
pl step attempts "<pipeline>#<run>/<step>"     # each attempt: status, duration, the image it ran in
pl binding status "<pipeline>"                 # reconcile result, problems, warnings
pl attempts                                    # what's running across pipelines
pl run critical-path "<pipeline>" [--since-version V | --from N --to M] [--step X]   # where the time goes
```

Add `--json` for machine-readable output. A step shown as `excluded` wasn't part of that run (its
`when` didn't match); `skipped` means it was skipped (handler or a missing input).

A **matrix step** runs once per cell (one combination of its axes); `pl run get` lists the cells
under it. A cell's address is the step with its values: `"<pipeline>#<run>/<step>[os=linux,arch=x64]"`.
Always quote it: zsh reads unquoted `[...]` as a glob. Logs, output, files, rerun and cancel work per
cell; the matrix step's own name reruns or cancels every cell. Block only the matrix step, which holds
all its cells. `pl dev run <step> --cell os=linux` runs chosen cells locally. Writing one:
`/docs/pipeline-reference.md` (Matrix steps).

**CI** checks pull requests into the bound branch when the pipeline package exports `ci`
(`checks()`). CI runs are separate from deploy runs, with their own numbers: `<pipeline>#ci<n>`.

```sh
pl ci ls "<pipeline>" [--closed]               # pull requests and their latest CI run
pl ci show "<pipeline>" <pr>                   # a pull request and its runs
pl ci get "<pipeline>#ci<n>"                   # stages and steps; a reused step names its origin
pl ci logs "<pipeline>#ci<n>/<step>"           # also output, files, file; --follow while running
pl ci rerun "<pipeline>" <pr>                  # steps that succeeded on the same tree are reused
pl ci cancel "<pipeline>#ci<n>"
pl ci queue "<pipeline>"                       # the merge queue, and what it merged or removed today
pl ci reliability "<pipeline>"                 # flaky CI steps (failed, then passed on the same tree) vs ones that catch real problems
```

**Landing a PR through the merge queue:** `pl ci merge "<pipeline>" <pr>` enqueues it; the queue tests
it (with others) on the current branch and merges it itself. `pl wait ci "<pipeline>" <pr> --queue`
waits until it merged (0) or was removed (1, with the reason); `pl ci dequeue` takes it out. Enqueue
only what the repo's CLAUDE.md lets you land yourself.

The result also shows on GitHub as the `olve/ci` status of the PR's head. A PR that changes the
pipeline's definition is tested with its own. Only pull requests by the GitHub logins in the
instance's `Ci:Authors` get CI; anyone else's (and a fork's) gets no run and no status. A CI step
can't declare `clusterAccess`.

A PR's CI can deploy a **preview** (SDK 2.0.0-beta.40 or later): its deploy steps declare
`reuse: false` and sit under `.when({ kind: "pull" }, …)`, and `checks().onClose(…)` removes it in
a close run (`kind: "close"`) once the PR closes or merges. A reused CI step may not read
`input.pull`. Deploy previews with a pipeline secret scoped to the preview namespace, never with
`clusterAccess` or CD credentials. `olve/preview` on the PR says where the preview is; it is not a
gate, so don't wait on it to merge. A preview whose teardown keeps failing shows in
`pl binding status`.

## Acting

- **Deploy** = push to the bound branch (rule 5), or `pl trigger "<pipeline>" --field k=v`.
- **Promote / change input of a finished run**: `pl run continue "<pipeline>#<run>" --field
  deployTo=prod` keeps completed stages and runs the rest.
- **Retry a step**: `pl step rerun "<pipeline>#<run>/<step>"`. In a failed or cancelled run the
  run continues downstream of the step on its own; in a succeeded run only the step reruns.
- **Debug a failed step locally**: `pl dev run <step> --from "<pipeline>#<run>"` in the repo runs the
  step from your source on that run's input, upstream outputs (files fetched on use) and config;
  edit the handler and run it again until it passes, then push. Secrets come from your environment
  (`--secret NAME=…`), never from the cluster: a step with secrets does real things, so confirm
  first. If `--from` is an unknown option, install the current `pl` (rule 1).
- **Stop**: `pl step cancel …` / `pl run cancel …`.
- **Pause a run** (`pl run pause|unpause "<pipeline>#<run>"`): holds one deploying run, where a
  step block holds every run reaching a step. The stage it is deploying finishes (retries, and a
  failure still fails it), but it starts no later stage until unpaused. Only unpause or being
  superseded by a newer run lifts it: a paused run that fails keeps its pause, so a rerun resumes it
  still paused. `pl run get`/`list` note `paused`. Pause only when the user asks (or in an incident
  they are driving), and don't unpause a run someone else paused without asking.
- **A step waiting for external input** (`pl input list`): never answer or decline it yourself
  (`pl input answer|decline`) unless the user tells you the answer for that step; report the
  address and what it asks.
- **Roll back** (`/docs/rollback.md`): `pl rollback "<pipeline>" --until-stage <stage> --build <run>`
  deploys an older build again from that stage on, as a new run ("rollback of #N") that reuses
  the build's outputs before the stage, with its input and code and today's config. It also blocks
  the stage's steps (kept whatever the outcome; lift with `pl step unblock "<pipeline>/<step>"`,
  printed per step) and pauses every running build that reached the stage or a later one (`pl run
  unpause "<pipeline>#<run>"`, printed per run). A prod-affecting action when prod is at or after
  the stage: confirm first. Without `--build` it lists the builds to pick from and changes
  nothing. A build qualifies when it finished on the active pipeline version, isn't itself a
  rollback run, its input includes the stage, and every step before the stage succeeded or was
  skipped (outputs still stored); otherwise it refuses with the reason. `--dry-run` (reads only)
  shows what each step does: its output is reused (before the stage), it runs again, it runs its
  rollback action (its own action, when the build ran it successfully) or it runs for the first
  time, and whether it publishes. `--yes` executes. One rollback per pipeline at a time (409: wait with
  `pl wait rollback "<pipeline>"`, 0 rolled back, 1 a step failed). A failed step ends the rollback
  run (the block stays); it is never rerun or continued: roll back again. Never unblock a stage or
  unpause a run someone else held without asking; unblock when the user says the rollback is done.
  A paused build's queued attempts at the stage run before the rollback's, so it deploys last.
  When running a step again would do the wrong thing (a publish step would publish a new
  version), give the step its own action in `.pipelines/`:
  `implement(step, handler, { rollback: async (input, { target, current }, ctx) => … })` gets the
  step's input (built from the target's outputs) and both builds' recorded outputs, returns the
  step's output (or nothing for the target's), and refuses by throwing. In a rollback run `ctx.run`
  is the rollback run, not the target (`target.run`, `target.version`). Needs SDK 2.0.0-beta.66 or
  later (`imageBuild` ships one, no rebuild, from 2.0.0-beta.67); test it with
  `testHandler(step, input, { rollback })`.
- **Block a step** (`pl step block|unblock "<pipeline>/<step>"`, `pl step blocked "<pipeline>"`):
  holds every run that reaches it. Only while working on the pipeline or its target, or in an
  incident, and only when the user asks; unblock when done. Never use it as an approval step, and
  don't unblock a step someone else blocked without asking. ("Gate" means a step that decides
  whether a run goes on: tests, visual regression.) Never add a manual promotion or approval step
  to a pipeline: pushes flow on their own.
- **Disabled pipelines** (status `Disabled` in `pl pipeline list` / `pl pipeline health`): no new
  runs start. Pushes are skipped and never replayed; `pl trigger`,
  `pl run rerun`, `pl step rerun` and `pl run continue` are refused with the reason. Runs in progress
  finish; reconcile and pull request CI carry on. `pl pipeline disable "<pipeline>" --reason "<why>"
  [--until 30d|<date>]` (the reason is required; `--until` enables it by itself),
  `pl pipeline enable "<pipeline>" [--push]` (`--push` also runs the branch head; nothing skipped is
  replayed otherwise), `pl pipeline disable-history "<pipeline>"` (who, when, why). Disable or enable
  only when the user asks, and don't enable a pipeline someone else disabled to get a run through;
  report the reason instead. A push to a disabled pipeline starts no run, so `pl wait push` would wait
  until its timeout: check `pl pipeline health` first.
- **Secrets**: `pl secret list "<pipeline>"`; set values from stdin or `--from-env` (never put a
  value on the command line or in output). Deleting a secret the config references needs `--force`
  and holds new runs until it's set again; confirm first. When the value is a token with a known
  lifetime, pass `--expires <date|90d>`: the pipeline then warns from 14 days before which secret
  to replace (`pl pipeline health`, the overview); nothing is deleted at expiry.
- **Config** (the per-instance values a pipeline declares with `config(...)`: targets, auth, …):
  `pl config get "<pipeline>" > app.yml`, edit, `pl config set "<pipeline>" -f app.yml`;
  `pl config history|rollback|check`. Every save is a new numbered snapshot (`config #N`) validated
  against the schema. Config is readable; anything sensitive is a secret it references
  (`{ secret: NAME }`). Changing config that targets prod is a prod-affecting action (rule 6).
- **Deploy targets are config**: where a pipeline using `deployTarget()` / `helmTarget()` deploys
  is `target.<stage>.kind` in its config: `inCluster` or `ssh` (helm), `compose` (a Docker Compose
  deployer, `/docs/compose-deploy.md`) or `none` (not deployed). Changing it is a config change
  (`pl config set`, then a new run), not a pipeline change.
- **Pending / held versions**: a new version whose config or referenced secrets aren't satisfied
  stays **pending** (the active one keeps running; pushes wait). `pl binding status` names what's
  missing; set it and the version activates by itself. Don't work around it with `pl pipeline switch`.
- **Runs pin their config** like their version (`pl run get` shows `vN, config #M`): `run continue`
  and `step rerun` reuse it; picking up new config needs a new run.

## Don't

- Don't treat `.pipelines/` as example config — it's live deployment config.
- Don't poll with `sleep` loops, `curl` or `watch`; use `pl wait`.
- Don't log in for the user, copy tokens, or edit `~/.pl`.
- Don't answer usage questions from memory or the service source; read the instance's `/docs`.
