# Olve.Template.Api — patterns

Each entry is stated in the template's own docs or shown by its code, or runs in production in
Olve.Pipelines or Olve.Regression. The service's own docs win over this file. Paths are in a generated
service (`<Service>` is its name) unless a repo is named; Olve.Pipelines and Olve.Regression paths are on
their `main` (`OliverVea/Olve.Pipelines`, `OliverVea/Olve.Regression`).

## Contract and handlers

- **One handler class per operation.** Each contract operation has one `[OperationHandler]` class that
  implements the generated `I<Group><Op>Handler` and returns a variant of its response union. Every
  endpoint is a contract operation, the SPA's files aside. Source: `CONTRIBUTING.md` "The contract",
  `docs/STANDARDS.md` "API behaviour"; example `src/backend/<Service>/Messages/MessageHandlers.cs` (it
  holds six types; `docs/STANDARDS.md` asks for one C# type per file).
- **Constrain in the contract, validate the rest.** Request bodies carry their limits in TypeSpec
  (`@minLength`, `@maxLength`, …), so a handler only sees input that meets them. A rule the contract can't
  state goes in a validator, returning a `Result`, that the handler calls first. Source:
  `docs/STANDARDS.md`; `src/spec/messages.tsp`, `MessageRequestValidator` in `Messages/MessageHandlers.cs`.
- **A domain record apart from the wire type.** The store holds a domain record
  (`Message(Id<Message> Id, string Text, DateTimeOffset CreatedAt) : IHasId<Id<Message>>`); handlers map it to the generated
  contract type with a `ToContract()` extension, and turn the contract's `Guid` back into an `Id<T>`.
  Source: `Messages/Message.cs`, `MessageMapping` in `Messages/MessageHandlers.cs`; Olve.Regression
  `src/backend/Olve.Regression/Runs/RunMapping.cs`.
- **Paged lists over a stable order.** A list operation is `@paged(#{ defaultLimit, maxLimit })` and
  answers `Slice<T> | BadRequest`; the contract's lint ruleset warns on a `GET` list that is neither
  `@paged` nor `@unpaged("<reason>")`. The handler is one expression over the store:
  `store.List().OrderBy(m => m.CreatedAt).ThenBy(m => m.Id.Value.Value).Paginate(request.Pagination).Map(m => m.ToContract())`.
  The order is over fields that never change (a creation time from the injected `TimeProvider`, then
  the id), so pages don't skip or repeat items while the list changes; random `Id<T>` GUIDs alone give a
  stable order that isn't by age. A bad `offset` or `limit` is the runtime's 400. Source:
  `docs/STANDARDS.md` "API behaviour", `CONTRIBUTING.md` "The contract"; `src/spec/messages.tsp`,
  `ListMessagesHandler` in `Messages/MessageHandlers.cs`; skill `olve-typespec`.
- **Anonymous by exception.** The fallback policy requires a token on every endpoint; `MapApi` in
  `Configuration/ApiConfiguration.cs` opens one with `.AllowAnonymous()`, with a comment saying why when
  it isn't obvious. Source: `docs/STANDARDS.md`.
- **HTTP semantics.** `GET` has no side effects; `PUT` and `DELETE` are idempotent; a creating `POST`
  should accept an `Idempotency-Key`; an unknown id answers the declared 404 and any other problem 400;
  timestamps are UTC ISO-8601 and ids opaque strings. Source: `docs/STANDARDS.md` "API behaviour", the
  full list.

## Errors

- **Expected failures are `Result`s.** Return a `Result` with its `ResultProblem`s and answer the
  operation's declared error response (`Problem[]`, `src/spec/errors.tsp`); never throw for an expected
  failure. Read a `Result` with `TryPickProblems` (or `Pick`), never `.Value!`. Source:
  `docs/STANDARDS.md`, `CLAUDE.md` "Conventions"; `Messages/MessageHandlers.cs`; skill `olve-results`.

## State

- **`Id<T>` in code, `Guid` at the boundary.** Hand-written code uses `Id<T>`; a raw `Guid` appears only
  where the generated contract hands one over. Source: `docs/STANDARDS.md`; `Messages/Message.cs`.
- **An `EntityStore<T>` per entity, persisted behind `ISnapshotStore`.** Register the store as a
  singleton and add `AddEntityStorePersistence<T>` with serialize and deserialize delegates over the
  source-generated `AppJsonContext`. `Storage:Mode=Persistent` registers `FileSnapshotStore`; another
  backend (S3, a database) is another `ISnapshotStore` at registration, with no change to the store or
  the handlers. Source: `CONTRIBUTING.md` "Persistence"; `Messages/MessageServices.cs`, `Stores/`. In
  production, Olve.Regression keeps all its state this way, in S3 when `Storage:Endpoint` is set (its
  `CONTRIBUTING.md` "Persistence").
- **One-shot startup work is an `IAsyncOnStartup`.** It runs after the host has started and the
  persisters have loaded, so it sees the stored state: the seeder seeds only an empty store. Source:
  `Program.cs`, `Messages/MessageSeeder.cs`.

## Events and background work

- **Explicit wiring, one line per subscription.** An `EntityStore<T>` raises `OnAdded`, `OnUpdated` and
  `OnDeleted` after each write. Subscribe in one registration class that runs once at startup, one line
  per subscription, rather than through generic infrastructure (until three real cases share the shape).
  Olve.Pipelines' `ChangeEventRegistration` maps its domain events to server-sent-event broadcasts this
  way; it runs as Pipelines' own `IRunOnStartup`, where a template service has `IAsyncOnStartup`. Store
  event handlers are isolated from each other: a throwing one reaches `EventDispatch.OnHandlerException`,
  which `Program.cs` logs. Source: `docs/STANDARDS.md` "Code", `Program.cs`; Olve.Pipelines
  `src/backend/Olve.Pipelines/Streaming/ChangeEventRegistration.cs` and its `CLAUDE.md` "Explicit event
  registration".
- **Server-sent events through the contract** (not in the template; as Olve.Pipelines does it). A
  streaming operation returns `SSEStream<E>` from `@typespec/sse`, where `E` is a union marked
  `@TypeSpec.Events.events`; its handler answers `Ok` with an `IAsyncEnumerable<ServerSentEvent<…>>`.
  Pipelines fans out through a broadcaster with a bounded channel per client (a client that falls behind
  is disconnected), event ids `<boot>-<seq>` so a reconnect's `Last-Event-ID` shows whether it missed
  anything (then a `resync` event, no replay), and a heartbeat. The contract needs `@typespec/sse`,
  `@typespec/events` and `@typespec/streams` in `src/spec/package.json`. Source: Olve.Pipelines
  `src/spec/events.tsp`, `src/spec/package.json`, `src/backend/Olve.Pipelines/Streaming/`
  (`EventHandlers.cs`, `ChangeBroadcaster.cs`, `SseStreams.cs`).
- **Outbound delivery as an outbox** (not in the template; as Olve.Regression does it). Work that must
  reach another system is queued in a persisted store and drained by a `BackgroundService` on a
  `PeriodicTimer` built with the injected `TimeProvider`. Each tick sends what is due and deletes what was
  delivered; a failure is rescheduled with capped exponential backoff and dropped after a limit; an
  exception in a tick is logged and the loop carries on. Source: Olve.Regression
  `src/backend/Olve.Regression/Callbacks/CallbackSender.cs` (`CallbackSender`, `CallbackDeliveryService`),
  its `CONTRIBUTING.md` "Callbacks".

## Time and JSON

- **Time from an injected `TimeProvider`.** `BannedSymbols.txt` fails the build on `DateTime.Now`,
  `UtcNow` and `Today`, `DateTimeOffset.Now` and `UtcNow`, and `Thread.Sleep`. Tests use `FakeTimeProvider`
  (`Microsoft.Extensions.TimeProvider.Testing`) or wait on a signal, never a fixed sleep. Source:
  `docs/STANDARDS.md`, `src/backend/<Service>/BannedSymbols.txt`;
  `src/backend/<Service>.UnitTests/Stores/EntityStorePersisterTests.cs`.
- **Source-generated JSON only.** The contract's generated context covers the API; types you persist go
  in `AppJsonContext`, each closed `Id<T>` registered explicitly. In-process tests run JIT, so after
  touching serialization run `tools/api-image.sh` against the AOT image. A new dependency must work under
  Native AOT (Olve.Pipelines' `CLAUDE.md` rules out EF Core for this). Source: `docs/STANDARDS.md`,
  `AppJsonContext.cs`, `CONTRIBUTING.md` "Tests".

## Tests

- **API tests run unchanged against any target.** They talk raw HTTP through `ApiTarget` (in-process, the
  Docker image, or beta through `API_BASE_URL`); assert only on data they create, never on counts or
  seeded data; get a token from `ApiTarget.CreateAuthenticatedClient()`, which skips the test where none
  can be minted; and read hand-written wire records (`Wire.cs`), not the service's types, so a renamed
  field fails a test. Source: `docs/STANDARDS.md` "Tests"; `src/backend/<Service>.ApiTests/ApiTarget.cs`,
  `Wire.cs`.
- **Unit tests** use TUnit (`await Assert.That(…)`), Rocks for mocks, and Olve.Results.TUnit for results
  (`Succeeded()`, `Failed()`). A rejection test asserts the problem's message; near-identical tests are
  data rows of one test; a flake is a defect to fix, never retried; tests that run on every push make no
  paid calls. Source: `docs/STANDARDS.md` "Tests";
  `src/backend/<Service>.UnitTests/Messages/MessageRequestValidatorTests.cs`; skill `olve-results-tunit`.

## Frontend

- **Only through the generated client.** Components call the Hey API client (`@api/*`) with the client
  from `src/frontend/src/api-client.ts`, through `unwrap`, which returns the body or throws an `ApiError`
  carrying the status and the contract's problems. Source: `CONTRIBUTING.md` "The contract",
  `src/frontend/README.md` "The API client".
- **Explicit render.** Components extend `BaseElement` and call `render()` themselves after a state
  change; nothing re-renders on its own, and a test holds that. A component that outgrows it can switch
  its own base to Lit. Source: `src/frontend/README.md` "Stance", `src/frontend/src/base-element.ts`.
- **Mock first.** UI work starts with a mock the owner approves: load `ovea-ui-mocks`. Source: `CLAUDE.md`.
- **Service-worker handlers** (`push`, `notificationclick`, …) go in `src/frontend/src/sw/extensions.js`;
  the shell stays as it is. Source: `CONTRIBUTING.md` "The installable app (PWA)".

## Configuration

- **Local config through `dotnet user-secrets`**, not appsettings files, once the service has its own
  `UserSecretsId` ([SKILL.md](SKILL.md), "After generating"). Package versions live only in
  `Directory.Packages.props`. Source: `CLAUDE.md` "Conventions".
