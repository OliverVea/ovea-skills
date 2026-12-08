#!/usr/bin/env bash
# Builds a throwaway repo for one olve-template-api triggering case.
# Usage: make-repo.sh [aspnet|node|empty]
#   (none)  a service generated from the olve-api template
#   aspnet  a plain ASP.NET Core minimal API, not from the template
#   node    a small Node project
#   empty   a notes repo with nothing in it yet
set -euo pipefail
git init -q -b main .
git config user.email eval@example.invalid
git config user.name eval

service() {
  mkdir -p src/spec src/backend/Acme.Widgets/Messages tools
  cat > CLAUDE.md <<'M'
# CLAUDE.md

Acme.Widgets: a spec-first .NET API service, from the `olve-api` template.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the layout, build, configuration, contract, tests and deploy.
Follow [`docs/STANDARDS.md`](docs/STANDARDS.md).
M
  cat > .template.json <<'J'
{
  "template": "olve-api",
  "version": "2026.11.25.25",
  "features": {}
}
J
  cat > src/spec/main.tsp <<'T'
import "@typespec/http";
import "./messages.tsp";

using Http;

@service(#{ title: "Acme.Widgets" })
@useAuth(BearerAuth)
namespace Service;
T
  cat > src/spec/messages.tsp <<'T'
import "@typespec/http";

using Http;

namespace Service;

model Message {
  @format("uuid") id: string;
  text: string;
}

model MessageRequest {
  @minLength(1) @maxLength(280) text: string;
}

@route("/api/messages")
interface Messages {
  @get list(@query page?: int32, @query pageSize?: int32): Message[];
  @post create(@body body: MessageRequest): Message;
}
T
  cat > src/spec/tspconfig.yaml <<'Y'
output-dir: "{project-root}/../../artifacts"
emit:
  - "@typespec/openapi3"
  - "@olivervea/typespec-csharp"
options:
  "@olivervea/typespec-csharp":
    emitter-output-dir: "{output-dir}/generated"
    namespace: "Acme.Widgets.Contract"
Y
  cat > src/backend/Acme.Widgets/Messages/Message.cs <<'C'
using Olve.Utilities.Ids;
using Olve.Utilities.Lookup;

namespace Acme.Widgets.Messages;

public sealed record Message(Id<Message> Id, string Text) : IHasId<Id<Message>>;
C
  cat > src/backend/Acme.Widgets/Messages/MessageHandlers.cs <<'C'
using Olve.TypeSpec;
using Olve.Utilities.Ids;
using Olve.Utilities.Stores;

namespace Acme.Widgets.Messages;

[OperationHandler]
public sealed class CreateMessageHandler(EntityStore<Message> store) : Contract.IMessagesCreateHandler
{
    public Task<Contract.MessagesCreateResponse> HandleAsync(Contract.MessagesCreateRequest request, CancellationToken cancellationToken)
    {
        var message = new Message(Id.New<Message>(), request.Body.Text);
        store.Set(message);
        return Task.FromResult<Contract.MessagesCreateResponse>(new Contract.Message { Id = message.Id.Value.Value, Text = message.Text });
    }
}
C
  cat > src/backend/Acme.Widgets/Messages/MessageServices.cs <<'C'
using Olve.Utilities.Stores;

namespace Acme.Widgets.Messages;

public static class MessageServices
{
    public static void AddMessageServices(this IServiceCollection services) =>
        services.AddSingleton(new EntityStore<Message>([]));
}
C
  printf '#!/usr/bin/env bash\n# What the pipeline checks: the contract, formatting, the frontend, the build; --full adds the tests.\n' > tools/check.sh
  printf '# Acme.Widgets\n\nWidgets for Acme: an API and a small web UI.\n' > README.md
}

aspnet() {
  mkdir -p src/Shop/Orders
  cat > src/Shop/Shop.csproj <<'X'
<Project Sdk="Microsoft.NET.Sdk.Web">
  <PropertyGroup><TargetFramework>net10.0</TargetFramework><Nullable>enable</Nullable></PropertyGroup>
</Project>
X
  cat > src/Shop/Orders/Order.cs <<'C'
namespace Shop.Orders;

public sealed record Order(Guid Id, string Customer, decimal Total);
C
  cat > src/Shop/Orders/OrderService.cs <<'C'
namespace Shop.Orders;

public sealed class OrderService
{
    private readonly List<Order> _orders = [];
    public IReadOnlyList<Order> List() => _orders;
    public void Add(Order order) => _orders.Add(order);
}
C
  cat > src/Shop/Program.cs <<'C'
using Shop.Orders;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddSingleton<OrderService>();
var app = builder.Build();
app.MapGet("/orders", (OrderService orders) => orders.List());
app.MapPost("/orders", (Order order, OrderService orders) => { orders.Add(order); return Results.Created($"/orders/{order.Id}", order); });
app.Run();
C
  printf '# shop\n\nA small shop API (ASP.NET Core minimal API).\n' > README.md
}

node() {
  mkdir -p src
  cat > package.json <<'J'
{ "name": "photo-tools", "version": "0.2.0", "private": true, "type": "module",
  "scripts": { "start": "node src/index.js", "test": "node --test" } }
J
  printf 'import { readdir } from "node:fs/promises";\nconsole.log(await readdir(process.argv[2] ?? "."));\n' > src/index.js
  printf '# photo-tools\n\nSmall scripts for sorting family photos.\n' > README.md
}

empty() {
  printf '# ideas\n\nNotes and sketches for things to build.\n' > README.md
}

case "${1:-}" in
  "") service ;;
  aspnet) aspnet ;;
  node) node ;;
  empty) empty ;;
  *) echo "unknown fixture: $1" >&2; exit 1 ;;
esac
git add -A && git commit -q -m init
