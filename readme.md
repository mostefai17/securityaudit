
# Website Security Auditor 🔒

A Django-based web application for comprehensive security auditing of websites.

## Features ✨

- **Website Reachability**: Verify website accessibility
- **SSL/TLS Validation**: Check certificate validity & expiration
- **Security Headers**: Audit HTTP security headers (HSTS, CSP, X-Frame-Options, etc.)
- **Robots.txt Verification**: Validate robots.txt configuration
- **Sitemap Analysis**: Check and validate XML sitemaps
- **Security Scoring**: Overall security rating

## Tech Stack

- Python 3.12+
- Django 6.x
- Bootstrap 5
- requests, cryptography, robots parser libraries

## Quick Start

### Prerequisites
```bash
python --version  # Should be 3.12+
```
---
### Project Structure

scanner/
├── services/          # Business logic
│   ├── audit.py      # Main orchestrator
│   ├── website.py    # Reachability checks
│   ├── ssl_check.py  # SSL validation
│   ├── headers.py    # Headers analysis
│   └── robots.py     # Robots.txt checks
├── views.py          # Request handlers
├── forms.py          # Django forms
└── urls.py           # URL routing

## Maintenance checks

Two workflows keep the project healthy:

| Workflow | When it runs | What it checks |
| --- | --- | --- |
| `python-app.yml` | every pull request / push to `development` | Ruff lint, Ruff format, pytest |
| `maintenance.yml` | every Friday 11:45 UTC, or by hand from the Actions tab | dependency upgrades, lockfile, CVEs, risky code |

`maintenance.yml` steps, with the command to reproduce them locally:

| Step | Command | What to do when it fails |
| --- | --- | --- |
| List available upgrades | `uv lock --upgrade --dry-run` | informational only, it never changes `uv.lock` |
| Lockfile in sync | `uv lock --check` | run `uv lock`, commit `uv.lock` |
| Known vulnerabilities | `uv run --with pip-audit pip-audit` | `uv lock --upgrade-package <name>`, then `uv sync` |
| Risky code patterns | `uv run bandit -r scanner securityaudit -x scanner/migrations -ll` | fix the reported line, or add `# nosec BXXX` with a reason |

The pull-request workflow also checks Ruff formatting/lint, Bandit, migration
consistency, production Django settings, tests, and a Docker image build. It
uses a temporary PostgreSQL service so migration checks exercise the same
database engine as the application. `check --deploy` may still report HSTS
warnings: subdomain/preload policy should only be enabled after choosing a
production domain and confirming its HTTPS coverage. Pyright remains available
locally but is not yet a CI gate because existing Django typing errors need a
separate cleanup.

### (Important) Upgrading dependencies

`uv sync --upgrade` is a local command, not a CI step: the runner is thrown away
after the job, so an upgrade there would never reach the repository. The
procedure is:

```bash
uv sync --upgrade            # upgrade everything to the newest allowed versions
uv run ruff check .          # lint
uv run pytest                # make sure nothing broke
git add uv.lock pyproject.toml && git commit -m "chore: upgrade dependencies"
```

`pyproject.toml` defines compatible version ranges while `uv.lock` records the
exact resolved versions. CI uses `uv sync --locked` to install those exact
versions.
Upgrade one package at a time with `uv lock --upgrade-package <name>` if a full
upgrade breaks something.

## Local development with Compose

Copy `.env.example` to `.env`, replace both placeholder secrets, then start the
stack:

```bash
cp .env.example .env
uv sync --locked --group dev
docker compose up --build --wait
```

Compose waits until PostgreSQL accepts connections, then applies migrations and
collects static files before starting Gunicorn in reload mode. This startup
sequence is intended for a single local development stack. Kubernetes uses a
separate migration Job so multiple web replicas do not race to migrate.

The image contains only runtime dependencies and runs as UID 1000. Static files
are collected during the image build and served by WhiteNoise; the container
health check verifies that the process is responding at `/healthz/`.

Pytest uses `securityaudit.test_settings`, which supplies test-only values
before the production settings module is imported. It does not weaken the
fail-fast requirements of `securityaudit.settings` in the application image.

## Minikube deployment

The Kubernetes manifests are configured for the current HTTP NodePort Minikube
setup, not for a public HTTPS deployment. Get the current Minikube IP with `minikube ip` and use it consistently in
`k8s/configmap.yaml` for `ALLOWED_HOSTS` and
`CSRF_TRUSTED_ORIGINS`. The NodePort origin must include the port and use the
scheme the browser actually connects with (currently `http://...:30080`).
`SECURE_SSL_REDIRECT` and secure cookies are disabled for this local HTTP
environment; enable them only after a TLS-terminating ingress or proxy is
configured.

Create the Kubernetes Secret without committing it. Set `POSTGRES_PASSWORD` in
your shell first:

```bash
export POSTGRES_PASSWORD='your-database-password'
SECRET_KEY="$(python -c 'import secrets; print(secrets.token_urlsafe(64))')"
kubectl create secret generic django-secrets \
  --from-literal=SECRET_KEY="$SECRET_KEY" \
  --from-literal=POSTGRES_PASSWORD="$POSTGRES_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -
unset SECRET_KEY POSTGRES_PASSWORD
```

Only secret values belong in this Secret. Non-secret configuration comes from
the ConfigMap; keeping each variable in one source avoids Kubernetes `envFrom`
precedence making a ConfigMap value appear to have no effect.

`postgres-external.yaml` is a template because the host database IP is specific
to your machine. Set `DB_HOST_IP` to an address reachable from Minikube, then
render it before applying:

```bash
export DB_HOST_IP='your-reachable-database-ip'
envsubst < postgres-external.yaml | kubectl apply -f -
kubectl apply -f k8s/configmap.yaml
```

Build an image tagged with the commit SHA. Use the same image for the migration
Job and web Deployment:

```bash
GIT_SHA="$(git rev-parse --short=12 HEAD)"
minikube image build -t "scanner-app:$GIT_SHA" .
kubectl delete job security-audit-migrate --ignore-not-found
sed "s|scanner-app:local|scanner-app:$GIT_SHA|g" k8s/migration-job.yaml \
  | kubectl apply -f -
kubectl wait --for=condition=complete job/security-audit-migrate --timeout=180s
sed "s|scanner-app:local|scanner-app:$GIT_SHA|g" k8s/deployment.yaml \
  | kubectl apply -f -
kubectl rollout status deployment/security-audit
```

Commit the code before building so the SHA identifies the image contents.
The checked-in `local` tag keeps each manifest valid YAML. The commands above
substitute a unique Git SHA at deployment time, so `IfNotPresent` cannot
silently reuse an older image under a reused tag. Run the migration Job and wait
for it to complete before applying the web Deployment.

Verify the service and its health endpoints:

```bash
MINIKUBE_IP="$(minikube ip)"
curl --fail "http://${MINIKUBE_IP}:30080/healthz/"
curl --fail "http://${MINIKUBE_IP}:30080/readyz/"
kubectl get pods,deployments,jobs
```

`/healthz/` reports whether the web process is alive; `/readyz/` checks the
database connection and removes an unready pod from Service traffic without
restarting every pod during a database outage. CI runs Django's migration
consistency and production-settings checks, the test suite, static analysis,
and a container build. The manual workflow currently validates an image only;
it does not deploy to a hosting provider.

