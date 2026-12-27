# Microshop: 5 microservices + frontend + Postgres + Redis

```
 Browser (frontend/)
    │  HTTP  /  and  /api/*
    ▼
 ┌──────────────┐  JWT auth · Redis rate-limit · token revocation · serves the SPA
 │   gateway    │──────────────────────────────────────────────────────────────┐
 └──┬────┬────┬─┘                                                              │
    │    │    │    (x-internal-token + x-user-* headers)                       │
    ▼    ▼    ▼                       ▼                                         │
 user-svc  product-svc ◄── HTTP ── order-svc        notification-svc           │
 :3001     :3002     (reserve/release) :3003          :3004                     │
    │         │                         │                ▲                      │
    │         │                         │   Redis Stream │ "events"             │
    └─────────┴──── publish events ─────┴───────────────┘                      │
    │         │                         │                │                      │
 users_db  products_db              orders_db      notifications_db   (Postgres, one DB per service)
    └─────────────── Redis: cache · sessions/revocation · rate limit · event stream ──┘
```

| Service | Responsibility | Data | Cache / Redis use |
|---|---|---|---|
| **gateway** | Single entry point, JWT verification, routing, frontend hosting, aggregated `/api/health` | none | rate limiting, revoked-token check |
| **user-service** | Register / login / logout / profile / admin user list | `users_db` | profile cache, token blacklist, login brute-force counter |
| **product-service** | Catalogue + admin CRUD + atomic stock reservation | `products_db` | cache-aside for list & items, invalidated on every write |
| **order-service** | Place / list / cancel orders (saga: reserve stock → persist → compensate on failure), idempotency keys | `orders_db` | per-user order cache, idempotency keys |
| **notification-service** | Consumes domain events and creates in-app notifications | `notifications_db` | Redis Streams consumer group, unread-count cache |

Events on the `events` stream: `user.registered`, `order.created`, `order.cancelled`, `product.created`.

## Run with Docker (recommended)

```bash
./scripts/generate-secrets.sh
docker compose up --build
```
Open **http://localhost:8080**. The admin email is `admin@shop.local`; its randomly generated password is stored in the private `.env` file.

Only the gateway is exposed in the regular Compose setup. To run the tests, use the CI-only override,
which binds Postgres, Redis, and the product service to loopback:

```bash
docker compose -f docker-compose.yml -f docker-compose.ci.yml up --build --detach
set -a
. ./.env
set +a
GATEWAY_URL="http://localhost:${GATEWAY_PORT}" \
REDIS_URL="redis://:${REDIS_PASSWORD}@localhost:6379" \
DATABASE_BASE_URL="postgres://${POSTGRES_USER}:${POSTGRES_PASSWORD}@localhost:5432" \
PRODUCT_DIRECT_URL=http://localhost:3002 \
./scripts/test.sh
docker compose -f docker-compose.yml -f docker-compose.ci.yml down --volumes
```

## Build and publish images

Container builds run only when manually started from **Actions → Build containers → Run workflow**.
Choose one service, `all`, or `last-changed`. The workflow runs Gitleaks, Semgrep SAST, Hadolint,
Trivy image scans, and the Compose integration suite, uploads reports as `container-scan-reports`,
then fails its final gate if any test, scan, or image build fails. GHCR publishing only starts after
that gate passes. Images get a
`sha-<commit>` tag and `latest` on `main`. For a full-stack EKS deployment, choose `all` so the
same commit SHA tag exists for all five images.

The separate **Security scans** workflow runs the Compose integration suite on pushes and pull
requests to `main`. It blocks on
secret findings, Semgrep SAST findings, HIGH/CRITICAL dependency and filesystem vulnerabilities,
Dockerfile lint findings, HIGH/CRITICAL findings in Kubernetes, Helm, and Compose configuration,
and fixable HIGH/CRITICAL findings in all five built service images. It runs the full set of scans,
uploads available reports as `push-scan-reports`, then fails the workflow if any scan or image
build failed. Both workflows use the root `.gitleaksignore`; its current fingerprints suppress only
the known encrypted SealedSecret ciphertext matches.

## Deploy to EKS

The manual **Deploy to EKS** workflow uses GitHub OIDC to assume an AWS role through STS, verifies
that all five GHCR images exist for the requested tag, then applies the full stack and waits for
the application Deployments and Postgres/Redis StatefulSets. Run **Build containers** with
`service=all` first, then provide that run's `sha-<commit>` tag when dispatching **Deploy to EKS**.

Configure a GitHub Environment named `eks-deploy` with these secrets:

- `AWS_ROLE_ARN`: IAM role trusted for this repository's GitHub OIDC identity and allowed to
  describe the target EKS cluster. Grant the role the required Kubernetes permissions through an
  EKS access entry/RBAC binding.
- `GHCR_USERNAME` and `GHCR_PULL_TOKEN`: GHCR account and token with `read:packages`.
- `K8S_ADMIN_EMAIL`, `K8S_ADMIN_PASSWORD`, `K8S_INTERNAL_TOKEN`, `K8S_JWT_SECRET`
- `K8S_POSTGRES_USER`, `K8S_POSTGRES_PASSWORD`, `K8S_REDIS_PASSWORD`

The target cluster must be reachable from the GitHub-hosted runner and have a default StorageClass
and an ingress controller. The deploy-specific Kustomize overlay applies the checked-in base
resources except the cluster-bound SealedSecret; the workflow creates `microservices-secrets` and
`ghcr-pull-secret` from the Environment secrets in the `default` namespace. AWS OIDC must be
enabled for the account, and the role trust policy should be restricted to this repository and the
`eks-deploy` Environment.

Create a GitHub Environment named `ghcr-publish` in **Settings → Environments**. Publishing waits
for any required environment approval. The workflow uses `GITHUB_TOKEN` with `packages: write`.
For existing GHCR packages, grant this repository **Write** access under each package's
**Package settings → Manage Actions access**; otherwise the registry can deny pushes even when
workflow login succeeds.

## Run without Docker

Needs Node 20+, PostgreSQL 14+ binaries and `redis-server` on the PATH (run as a non-root user):

```bash
./scripts/run-local.sh           # starts Postgres(5433), Redis(6380), all services, gateway(8080)
./scripts/run-local.sh --test    # same, then runs the API/integration suite
```

## Tests

* `tests/e2e.test.js`: 21 API/integration tests through the gateway, checking Postgres and Redis directly:
  health of every service's DB + cache, frontend serving, security (gateway bypass, header spoofing,
  path traversal to internal routes, roles), registration/login/bcrypt storage, cache HIT/MISS and
  invalidation, cross-service ordering, no partial reservation on insufficient stock, idempotency,
  order isolation between users, cancel → stock release, **no overselling under 12 concurrent orders**,
  async notifications via Redis Streams (all events acked), logout revocation, rate-limit headers.
* `tests/ui.test.js`: 3 headless-browser tests of the real frontend: register → shop → cart → order →
  stock updates → notifications badge → cancel → logout, plus the admin flow and error handling.

## API (through the gateway)

| Method | Path | Auth |
|---|---|---|
| POST | `/api/users/register`, `/api/users/login` | public |
| POST | `/api/users/logout` · GET/PATCH `/api/users/me` | user |
| GET | `/api/users` | admin |
| GET | `/api/products`, `/api/products/:id` | public |
| POST/PATCH/DELETE | `/api/products[/:id]` | admin |
| POST | `/api/orders` (optional `Idempotency-Key` header) | user |
| GET | `/api/orders`, `/api/orders/:id` · POST `/api/orders/:id/cancel` | user (own) / admin |
| GET | `/api/notifications`, `/api/notifications/unread-count` | user |
| POST | `/api/notifications/:id/read`, `/api/notifications/read-all` | user |
| GET | `/api/health` | public |

## Project layout

```
docker-compose.yml   infra/postgres/init.sql   .env.example
frontend/            index.html · app.js · styles.css (vanilla JS, no build step)
services/<name>/     package.json · Dockerfile · src/index.js · src/lib/ (copied from shared/)
shared/lib/          log · db · redis (cache + events) · http (app, auth, errors)
scripts/             run-local.sh · test.sh · sync-shared.sh
tests/               e2e.test.js · ui.test.js
```

Each service ships its own copy of `shared/lib` so it can be built and deployed independently.
Edit `shared/lib/*` then run `./scripts/sync-shared.sh`.
