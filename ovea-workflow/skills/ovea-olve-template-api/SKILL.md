---
name: ovea-olve-template-api
description: Oliver's `olve-api` dotnet new template (Olve.Template.Api) for spec-first .NET API services — a TypeSpec contract that generates the C# surface, Olve.Results, Id<T> and EntityStore<T> with snapshot persistence, JWT/OIDC with a bundled Dex, Native AOT, a Web Components SPA, a Helm chart and an Olve.Pipelines deploy. Use when working in a repo made from it (a `.template.json` naming `olve-api`, a `src/spec/` TypeSpec contract with `[OperationHandler]` classes), when adding an endpoint or feature, state, persistence, background work, streaming or tests; and when starting a new API or backend service for Oliver. Not for other .NET or web projects. Points to the service's own docs; reference.md holds the patterns proven in the template and in production.
---

# Olve.Template.Api — agent playbook

`olve-api` is Oliver's `dotnet new` template for an API service: a TypeSpec contract generates the
server's C# surface, the OpenAPI document and a TypeScript client; handlers, stores and a small SPA are
written by hand; Olve.Pipelines deploys it to beta, then prod. This skill is **how to start a service and
find your way in one**. The service's own docs are the authority: `CLAUDE.md`, `CONTRIBUTING.md`,
`docs/STANDARDS.md` and `docs/design/`. Where they and this skill differ, they win. Patterns proven in
the template and in production: [reference.md](reference.md).

Keep this skill in step with Olve.Template.Api: update it whenever a change there alters how an agent
starts a service or works in one.

## Recognize it

- `.template.json` with `"template": "olve-api"` and the template version the repo last synced with.
- `src/spec/*.tsp` with a `tspconfig.yaml` that emits `@olivervea/typespec-csharp`, `[OperationHandler]`
  classes in `src/backend/<Service>/`, `tools/check.sh`, `.pipelines/`.
- `<Service>` below is the name the service was generated with (`Olve.Template.Api` in the template repo).
- Two production services share the stack: Olve.Regression was generated from the template; Olve.Pipelines
  predates it (the same emitter and runtime, its own layout).

## What a service starts with

| Area | What | Where to read |
|---|---|---|
| Contract | TypeSpec in `src/spec/`, one `.tsp` per area. `dotnet build` compiles it (with bun) into the gitignored `artifacts/`: the C# surface from `@olivervea/typespec-csharp` on the `Olve.TypeSpec` runtime (records, response unions, an `I<Group><Op>Handler` per operation, routes, the JSON context), `openapi.json` and the Hey API client. Nothing generated is committed. | `CONTRIBUTING.md` "The contract"; skill `olve-typespec` |
| Errors | Olve.Results. Expected failures are declared responses of the operation, a `Problem[]` body (`src/spec/errors.tsp`), never exceptions. | skill `olve-results` |
| State | Domain records keyed by `Id<T>` in an `EntityStore<T>` (Olve.Utilities). `Storage:Mode` is `Ephemeral` (in memory, the default) or `Persistent` (JSON snapshots in `Storage:Directory`), behind the `ISnapshotStore` seam in `Stores/`. | `CONTRIBUTING.md` "Persistence" |
| Worked example | `Messages`: CRUD with a `@paged` list (`offset`/`limit`, `Slice<Message>`, oldest first by `createdAt`, ties by id), one handler class per operation, a validator, a welcome message seeded on startup. | `src/backend/<Service>/Messages/` |
| Auth | Every endpoint needs a JWT unless `MapApi` opens it. Deployed: a bundled Dex under `/dex` (GitHub upstream), an allowlist (`Auth:Allow:*`), machine tokens (`Auth:Tokens:<name>`). `Auth:SigningKey` for dev and tests. | `CONTRIBUTING.md` "Configuration" |
| Runtime | Native AOT, a chiseled image, JSON logs on stdout, OTLP export off until configured. Real time only from an injected `TimeProvider`. | `docs/STANDARDS.md` |
| SPA | `src/frontend/`: vanilla Web Components and TypeScript (Vite, bun) on the generated client, OIDC + PKCE login, served same-origin by the API. An installable PWA unless generated with `--pwa false`. | `src/frontend/README.md` |
| Tests | TUnit with Rocks mocks; raw-HTTP API tests that run in-process, against the Docker image (`tools/api-image.sh`) or against beta. | `CONTRIBUTING.md` "Tests" |
| Deploy | A Helm chart (a ClusterIP Service, no Ingress: routes live in Olve.Homelab) and `.pipelines/` on Olve.Pipelines: build ∥ `tools/check.sh --full`, deploy beta, the API tests against beta, deploy prod, a read-only smoke test. A push to `main` deploys. | `CONTRIBUTING.md` "Deploy"; skill `ovea-olve-pipelines` |
| Template parity | `.template.json` and `tools/template-parity.ts`: a report of what later template versions added. | `CONTRIBUTING.md` "Template parity" |

`olve-typespec`, `olve-results` and `olve-results-tunit` are in the `olve-packages` plugin, which the
service's `.claude/settings.json` enables.

## Start a new service

Needs the .NET SDK that `global.json` pins and [bun](https://bun.sh).

1. **Install or update the template** from NuGet: `dotnet new install Olve.Template.Api` (later
   `dotnet new update`).
2. **Agree the name with the owner**, then generate: `dotnet new olve-api -n <Company>.<Service>` (e.g.
   `Olve.Widgets`). The name becomes the solution and namespaces. Its kebab-case form (`olve-widgets`)
   becomes the hosts (`olve-widgets-private.ovea.pro`, `olve-widgets-beta.ovea.pro`), the Helm release,
   the Dex client id and the machine-token prefix. Its last segment is the installed app's short name.
   `--pwa false` leaves out the installable app and records that in `.template.json`.
3. **After generating:**
   - **Give the service its own `UserSecretsId`.** If `Directory.Build.props` still carries the
     template's id (`bb7510ca-51f0-4345-a273-8368b69a2524`), replace it with a new GUID (`uuidgen`, or
     `[guid]::NewGuid()` in PowerShell). Otherwise every service generated from the template shares one
     user-secrets store on a machine, `Auth:SigningKey` and every other local secret included.
   - `dotnet new` makes no git repo: `git init -b main`, then `git config core.hooksPath .githooks` (the
     pre-push check). If the post-action didn't make the scripts executable:
     `chmod +x tools/*.sh tools/template-parity.ts .githooks/pre-push`.
   - Replace the README's placeholder comment with what the service is and who it's for.
   - With the PWA: replace `src/frontend/public/icons/` and the manifest's name and colours with the
     service's own.
   - Without a UI: delete `src/frontend/`, the lines marked `DELETE-WITH-THE-FRONTEND` and the
     Dockerfile's frontend stage (`src/frontend/README.md`, "Continuous integration").
   - Build the first feature in the shape of `Messages`. Whether the example stays is the owner's call.
   - `tools/check.sh --full` passes before the first push.
4. **First deploy.** `CONTRIBUTING.md` "Deploy" lists what a fresh deploy needs per namespace: the routes
   in Olve.Homelab, a GitHub OAuth app per stage for Dex, beta's machine token, and the pipeline's
   secrets and config. The owner creates and sets those; load `ovea-olve-pipelines` for the pipeline
   side, and keep secret values out of the transcript.

## Work in a service

- **Its `CLAUDE.md` is the working agreement.** Read it first: ask before deciding design, scope or cost;
  never make a check pass by changing what it checks against; stop after three failed attempts; secrets
  stay out of the transcript. Its Publishing section says how changes land, and **a spec change needs the
  owner's approval of the spec alone** before the code behind it is built.
- **An API change** is a `.tsp` change plus the `[OperationHandler]` class behind each operation; a
  missing handler fails the build. Its client and frontend support land with it.
- **Lists are paged by default.** `tspconfig.yaml` turns on the `olve` lint ruleset
  (`@olivervea/typespec-csharp/olve`): a `GET` that returns a list is `@paged` (`Slice<T>`, a declared
  400) or says why not with `@unpaged("<reason>")`. The handler orders by a field that never changes,
  ties by id, then `.Paginate(request.Pagination)`; a client that needs every item uses `pageAll` from
  `@olivervea/typespec-csharp/paging`. Turning an existing array response into a `Slice` changes the wire
  shape: ask the owner. Skill `olve-typespec`.
- **UI work** starts with a mock the owner approves: load `ovea-ui-mocks`.
- **The pipeline:** load `ovea-olve-pipelines` before changing `.pipelines/` or running `pl`.
- **The gate is `tools/check.sh --full`**, what the pipeline's test step runs: the contract, formatting,
  the frontend, the pipeline, the build, the tests and the template-parity report. `--fix` formats first,
  `--changed` runs only what the change can break, and the pre-push hook runs `--hook`. After touching
  serialization, also run `tools/api-image.sh`: in-process tests run JIT and miss what breaks only in
  the AOT binary.
- **Template parity:** `bun tools/template-parity.ts` lists what later template versions added that the
  service lacks. Adopting, declining or marking a feature n/a in `.template.json` is the owner's call. A
  feature every service should have is proposed to the owner and flows up into the template (the template
  repo's `CONTRIBUTING.md`, "Features that flow up"); don't change the template from a service.

## Where to look

| Question | Where |
|---|---|
| Build, run, configuration keys, tests, deploy | `CONTRIBUTING.md` |
| MUST/SHOULD rules for the API, code and tests | `docs/STANDARDS.md` |
| The service's decisions and what's next | `docs/design/architecture.md`, `docs/design/roadmap.md` |
| The generated surface and the emitter | skill `olve-typespec`; [Olve.Utilities docs](https://olivervea.github.io/Olve.Utilities/) |
| Results, problems, their TUnit assertions | skills `olve-results`, `olve-results-tunit` |
| Patterns proven in production | [reference.md](reference.md) |
| The template and its newer versions | [OliverVea/Olve.Template.Api](https://github.com/OliverVea/Olve.Template.Api) (`main`): `README.md`, `CONTRIBUTING.md` |

## Don't

- Don't edit generated code or commit `artifacts/`; change the contract.
- Don't map endpoints by hand (`MapGet`, …): every endpoint but the SPA's files is a contract operation.
- Don't write a C# client for the API tests; they talk raw HTTP.
- Don't put local config in `appsettings` files; use `dotnet user-secrets`.
