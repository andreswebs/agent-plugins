# Tells, by stack

Read only the section for the stack you identified. Patterns are starting
points for the sweep in step 2; every hit is a candidate that still has to
survive step 3.

One pattern-writing rule, learned the hard way: match the **opening** of a state
container, never a closed empty literal. A pattern requiring `{}` misses
`const state = {` with its fields on the following lines, which is how the most
consequential kind of hidden state is usually written.

## Node and JavaScript

### 1. Process-local cache (Node)

```sh
rg -n --glob '!node_modules' -e 'new Map\(' -e 'new WeakMap\(' -e 'lru-cache' \
  -e 'node-cache' -e 'p-memoize|memoizee|memoize\(' -e 'quick-lru'
```

Already correct looks like: every cache read and write goes through a Redis,
Memcached, or database client.

### 2. Module-level mutable state (Node)

```sh
rg -n --glob '!node_modules' \
  '^\s*(const|let|var)\s+\w+\s*=\s*(\{|\[|new (Map|Set|WeakMap|WeakSet))'
rg -n --glob '!node_modules' -e '^\s*(let|var)\s+\w+\s*[=;]' -e '^\s*global\.\w+\s*='
```

The second pattern is the one that pays: a reassignable module binding is state
by definition. Then read each hit for a write reached from a request, job, or
event handler. That is the difference between a registry built at import and a
counter that drifts.

### 3. Timer-driven work (Node)

```sh
rg -n --glob '!node_modules' -e 'setInterval' -e 'node-cron|cron\.schedule' \
  -e 'agenda|bull|bullmq|bree|SyncedCron' -e 'later\.parse'
```

Boot hooks count, and are worse: top-level `await`, `Meteor.startup`, and work
kicked off in a `listen` callback all run once per replica. A migration or
backfill in one of these is the same defect with a larger blast radius.

Already correct looks like: work is claimed from a queue with an atomic
compare-and-set, or wrapped in a `SET key token NX PX ttl` lock.

### 4. Machine-bound identity (Node)

```sh
rg -n --glob '!node_modules' -e 'express-session|cookie-session|MemoryStore' \
  -e 'randomBytes' -e 'JWT_SECRET|SESSION_SECRET|jwtSecret' -e 'csurf|csrf'
```

The tell that hides best is a secret **generated** at start when config leaves it
blank, rather than read from config. Check the container entrypoint and any
`ensure*Secret` script, not just application code.

### 5. The edge (Node)

```sh
rg -n --glob '!node_modules' -e '/health|/healthz|/readyz|/livez' \
  -e 'SIGTERM' -e 'server\.close' -e 'lightship|terminus'
```

Absence is the finding here. Also check whether the orchestrator declares a
healthcheck for the app itself, or only for its datastores.

### 6. Sticky transport (Node)

```sh
rg -n --glob '!node_modules' -e 'socket\.io|SockJS|WebSocket|new WebSocketServer' \
  -e 'text/event-stream|EventSource' -e 'DDP_TRANSPORT|DISABLE_SOCKJS'
```

`socket.io` needs a Redis adapter across replicas. Meteor's DDP over SockJS needs
proxy affinity because of its long-polling fallback; `DDP_TRANSPORT=uws`
(Meteor 3.5+) drops the fallback and mostly removes the requirement, at the cost
of a distinct `packages.ddp-server.uws.port` per process on a shared host.

### Prerequisites (Node)

```sh
rg -n -e 'CMD|ENTRYPOINT' Dockerfile
rg -n -e 'nodemon|next dev|vite|meteor run|--watch' Dockerfile docker-compose*.yml
rg -n -e 'replSet|replicaSet=' docker-compose*.yml *.tf k8s/
rg -n --glob '!node_modules' -e 'writeFileSync|appendFileSync|createWriteStream|mkdirp' \
  -e 'multer|diskStorage'
```

- **One artifact**: a Dockerfile that starts a dev server, or a compose file that
  bind-mounts the repo, means each replica builds its own bundle. For Meteor
  specifically this is not just slow: `autoupdate` publishes a hash of the client
  files over DDP, so divergent bundles bounce a client between replicas in a
  reload loop. Build once in CI and pin `AUTOUPDATE_VERSION` to the git SHA.
- **Replicated data tier**: a single database container with no `--replSet`.
  Note that Meteor 3.5's change-streams reactivity requires MongoDB 6+ as a
  replica set; without one it silently falls back to polling.
- **Local writes**: exports, uploads, and rendered artifacts under the project
  directory, especially when a proxy serves them from that path.
- **Provisioned config**: settings generated per container at start rather than
  supplied identically to every replica.

## .NET

### 1. Process-local cache (.NET)

```sh
rg -n -tcs -e 'IMemoryCache|MemoryCache|AddMemoryCache|OutputCache'
```

Already correct looks like `IDistributedCache` with
`AddStackExchangeRedisCache`, which is the interface to code against even when
the backend starts out trivial.

### 2. Module-level mutable state (.NET)

```sh
rg -n -tcs -e 'static\s+(readonly\s+)?(ConcurrentDictionary|Dictionary|List|HashSet|Queue)' \
  -e 'AddSingleton'
```

`static readonly ConcurrentDictionary` is the canonical case: the reference is
readonly, the contents are not. Registered singletons holding mutable fields are
the same defect wearing dependency injection.

### 3. Timer-driven work (.NET)

```sh
rg -n -tcs -e 'BackgroundService|IHostedService|PeriodicTimer|System\.Threading\.Timer' \
  -e 'Quartz|Hangfire|Coravel'
```

Two `BackgroundService` instances with a time loop run the same job twice.
Hangfire and Quartz both support clustering; check it is configured, rather
than that the library is present.

### 4. Machine-bound identity (.NET)

```sh
rg -n -tcs -e 'AddDataProtection|AddSession|AddAntiforgery|AddAuthentication'
```

`AddDataProtection` without `PersistKeysToStackExchangeRedis`, a shared file
system, or `ProtectKeysWith` means each replica generates its own key ring, so
an auth ticket, antiforgery token, or protected payload from replica A fails on
replica B.

### 5. The edge (.NET)

```sh
rg -n -tcs -e 'AddHealthChecks|MapHealthChecks|IHostApplicationLifetime|ShutdownTimeout'
```

Look for readiness and liveness as separate endpoints, and for a shutdown path
that stops accepting work before the process exits.

### 6. Sticky transport (.NET)

```sh
rg -n -tcs -e 'MapHub|AddSignalR|IAsyncEnumerable.*stream'
```

SignalR across replicas needs a backplane, `AddStackExchangeRedis()` on the
SignalR builder, or affinity at the proxy.

### Prerequisites (.NET)

- **One artifact**: one published output deployed to every replica, not a build
  per host.
- **Replicated data tier**: single SQL Server or Postgres instance with no
  replica or failover.
- **Local writes**: writes under `ContentRootPath` or `WebRootPath`.
- **Provisioned config**: `appsettings.*.json` baked per instance, or secrets
  generated at first start.

## Any stack

No patterns, only the questions. Translate each into the local idiom, then run
the same qualifying test.

1. **Process-local cache**: where does a cache hit come from, and is that place
   inside the process?
2. **Module-level mutable state**: what does the process hold between requests
   that is written after boot? Look at whatever the language calls file-scope,
   package-level, class-static, or singleton.
3. **Timer-driven work**: what runs on a schedule or at startup, and what stops
   it running once per replica?
4. **Machine-bound identity**: what does the process sign, encrypt, or store
   with a key it generated itself?
5. **The edge**: what tells the router this instance is ready, and what happens
   to in-flight work when it stops?
6. **Sticky transport**: what connections outlive a single request, and does a
   client reconnecting elsewhere still work?

Then the four prerequisites: is the artifact built once, is the data tier
replicated, does anything write to local disk that is read back elsewhere, and
is config supplied identically to every replica?
