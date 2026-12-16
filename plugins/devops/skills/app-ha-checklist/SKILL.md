---
name: app-ha-checklist
description: Audit a service for what breaks at the second replica. Covers process-local cache, hidden state that diverges between instances, duplicated timer-driven work, machine-bound sessions and signing keys, a missing edge, and the deployment prerequisites for running more than one instance. Use when asked whether a service can run highly available, scale horizontally, sit behind a load balancer, or survive an instance dying, and when a replica count is about to change, a second instance is being added, or a proxy is going in front of a service.
metadata:
  argument-hint: "the service or repository to audit"
---

# What breaks at the second replica

Going from one instance to two is an architecture change; two to two hundred is
provisioning. This audit asks one question of a service (what does **the second
replica** see?) and hunts **hidden state**: anything a process keeps that a
second copy of it would not share.

## Steps

### 1. Identify the runtime and the deployment shape

Name the language and framework, how the deployable is built, what command
starts it, and where a replica count would be declared (compose, k8s, systemd,
process manager, CI). Then read the matching section of
[references/tells.md](references/tells.md).

Done when you can state the stack, the start command, and the file a replica
count would be set in.

### 2. Sweep for candidates

Work the six modes and four prerequisites below, using that section's patterns.
A hit is a **candidate**, not a finding.

Done when every pattern in the stack's section has been run and every hit is
recorded with `file:line`.

### 3. Qualify every candidate

Answer both questions in writing for each one:

- **Is it written after boot**, or only built once at import or startup?
- **Does divergence between replicas change something a user or an external
  system observes?**

A candidate becomes a finding only when both answers are yes. Record the
rejected ones with the question they failed. The reader needs to know a thing
was examined and cleared, not skipped.

Two real rejections, for calibration: a schema object assembled in a module-level
loop at import time fails the first question; an idempotent `updateMany` that
every instance runs on a timer fails the second.

Done when every candidate has both answers recorded.

### 4. Report the scorecard

One row per mode and per prerequisite, in the order below, none omitted:

| Mode | Verdict | Evidence |
| --- | --- | --- |

Verdicts are **breaks**, **already correct**, or **not applicable**. Every row
carries `file:line` evidence, including the rows that pass. "The only cache is
already external" is worth as much to the reader as a defect, and a row with no
evidence reads as unchecked.

Done when all ten rows have a verdict and evidence, and every finding names the
observable consequence that qualified it.

## The six modes

Hidden state, in the six places it hides:

1. **Process-local cache.** Each replica holds a different version of the data,
   and local invalidation reaches nobody else. Serving stale data past a write
   is the observable consequence.
2. **Module-level mutable state.** Counters, registries, accumulated readings,
   stateful singletons. Diverges silently, so the bugs surface weeks after the
   deploy and never reproduce locally. The most under-reported mode, because
   nothing about the code looks wrong at one replica.
3. **Timer-driven work.** A scheduled loop running on every instance executes
   the same job N times: duplicate charge, duplicate email, concurrent
   reprocessing, an outbound rate limit breached N-fold. Check work triggered at
   startup as well as on an interval: a migration or backfill in a boot hook is
   the same defect with a worse blast radius.
4. **Machine-bound identity.** Sessions, signing keys, token protection, CSRF
   secrets. A ticket issued by replica A has to verify on replica B.
5. **The edge.** Two replicas need something routing between them, and that
   brings a health check, graceful shutdown, and connection draining. Check
   whether readiness is distinct from liveness, and whether a deploy drops
   in-flight work.
6. **Sticky transport.** Long-lived connections such as websockets, SSE,
   streaming RPC, and server-push framework protocols, where a client
   reconnecting to a different replica must still work. Ask whether affinity is
   required, and whether the framework's own protocol assumes one server.

## The four prerequisites

These sit outside the six because you can see them without reading application
code, and in practice they dominate the cost:

1. **One artifact.** Is the deployable built once and byte-identical across
   replicas, or does each instance build its own? Divergent builds break more
   than reproducibility: frameworks that version the client bundle will bounce a
   client between replicas in a reload loop.
2. **Replicated data tier.** Is the database itself a single point of failure,
   and does the framework's change-propagation mechanism require a replica set
   or equivalent to work at all?
3. **Local writes.** Does anything write to local disk that another replica, or
   the proxy, later reads back? Generated exports, uploads, and rendered
   artifacts are the usual ones.
4. **Provisioned config.** Are settings and secrets supplied identically to
   every replica, or generated per instance at start? A per-container generated
   signing key is mode 4 arriving through the deployment.
