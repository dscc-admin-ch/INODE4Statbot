# statbot-db

Database provisioning and restoration tooling for **INODE4Statbot**. This directory contains:

1. **A Docker migration image** (`Dockerfile` + `entrypoint.sh`) that waits for PostgreSQL, creates the target database, downloads a compressed backup from S3 using the MinIO client (`mc`), and restores it via `psql`.
2. **A Helm chart** (`statbot-db-helm/`) that deploys a [CloudNativePG](https://cloudnative-pg.io/) PostgreSQL cluster, creates the required Kubernetes secrets, and runs the migration image as a one-off Kubernetes `Job`.

---

## Directory Structure

```text
statbot-db/
├── Dockerfile                  # Multi-stage build: compiles MinIO client (mc) into postgres:16-bookworm
├── entrypoint.sh               # Migration script executed by the container
└── statbot-db-helm/            # Helm chart for deploying the DB cluster and migration job
    ├── Chart.yaml
    ├── values.yaml
    └── templates/
        ├── db-secrets.yaml     # PostgreSQL and S3 Kubernetes Secrets
        ├── cluster.yaml        # CloudNativePG Cluster resource
        └── db-migration-job.yaml # Kubernetes Job running the migration image

```

---

## How the Components Connect

1. **`db-secrets.yaml`** creates two Kubernetes `Secret` objects in the release namespace from `values.yaml`:
* `postgresql-credentials` (`username`, `password` from `env.DB_USERNAME` and `env.DB_PASS`)
* `s3-credentials` (`access-key`, `secret-key`, `session-token` from `s3.*`)


2. **`cluster.yaml`** provisions a CloudNativePG `Cluster` (`postgresql.cnpg.io/v1`) with superuser access bound to `postgresql-credentials`. CloudNativePG automatically exposes a read-write service named `<clusterName>-rw`.
3. **`db-migration-job.yaml`** launches a Kubernetes `Job` (`<clusterName>-migration`) using the image built from `Dockerfile` (default: `dsccadminch/statbot-db`). It mounts credentials from both secrets and points `DB_HOST` to `<clusterName>-rw`.
4. **`entrypoint.sh`** runs inside the Job container and executes the restore pipeline:
* Polls `pg_isready` until the CloudNativePG cluster is accepting connections.
* Runs `CREATE DATABASE "<DB_DATABASE>"` against the `postgres` maintenance database.
* Configures the MinIO `s3` alias via `MC_HOST_s3` (over HTTPS, with optional `S3_SESSION_TOKEN`) and downloads `DB_LOCATION` to `/tmp/statbot/statbot.tar.gz`.
* Extracts the archive into `/tmp/statbot` and pipes `/tmp/statbot/restore.sql` into `psql`, rewriting `COPY` to `\copy` and `$$PATH$$` to `/tmp/statbot` on the fly.
* If `DB_SCHEMA` is set, ensures the schema exists via `CREATE SCHEMA IF NOT EXISTS <DB_SCHEMA>`.
* Once finished, Kubernetes cleans up the Job after `ttlSecondsAfterFinished: 300` (5 minutes). `backoffLimit` is set to `0` so failed runs do not retry automatically.



---

## Prerequisites

* **Kubernetes cluster** with the [CloudNativePG operator](https://cloudnative-pg.io/documentation/current/installation_upgrade/) installed.
* **Helm v3+**
* **S3-compatible object storage** containing the database backup archive (`statbot.tar.gz`) with a `restore.sql` file at its root.
* **Docker** (only if building or pushing a custom migration image).

---

## Building the Migration Image

```bash
docker build -t dsccadminch/statbot-db:<tag> .
docker push dsccadminch/statbot-db:<tag>

```

### Environment Variables (`entrypoint.sh`)

When running the container standalone (or via the Helm Job), the following environment variables are used:

| Variable | Required | Default | Description |
| --- | --- | --- | --- |
| `DB_HOST` | Yes | — | PostgreSQL hostname (set to `<clusterName>-rw` by the Helm Job) |
| `DB_PORT` | No | `5432` | PostgreSQL port |
| `DB_USERNAME` | Yes | — | PostgreSQL superuser/migration username |
| `DB_PASS` | Yes | — | PostgreSQL password |
| `DB_DATABASE` | Yes | — | Name of the database to create and restore into |
| `DB_SCHEMA` | No | — | Optional schema to create after restoration |
| `DB_LOCATION` | Yes | — | MinIO path to the backup archive (must start with `s3/`, e.g. `s3/bucket/path/statbot.tar.gz`) |
| `S3_ENDPOINT` | Yes | — | S3 endpoint host or URL (`http://` / `https://` prefixes are stripped automatically) |
| `S3_ACCESS_KEY` | Yes | — | S3 access key ID |
| `S3_SECRET_KEY` | Yes | — | S3 secret access key |
| `S3_SESSION_TOKEN` | No | — | Optional temporary S3 session token |

---

## Deploying with Helm

Install or upgrade the chart from the `statbot-db-helm/` directory, supplying your database password and S3 credentials:

```bash
helm upgrade --install statbot-db ./statbot-db-helm \
  --namespace <your-namespace> \
  --create-namespace \
  --set env.DB_PASS="<db-password>" \
  --set s3.endpoint="<s3-endpoint>" \
  --set s3.accessKeyId="<access-key>" \
  --set s3.secretAccessKey="<secret-key>" \
  --set s3.sessionToken="<session-token>"

```

### Key Configuration Values (`values.yaml`)

| Parameter | Default | Description |
| --- | --- | --- |
| `postgresql.clusterName` | `postgresql-cnpg-postgres` | Name of the CloudNativePG `Cluster` and prefix for the `-rw` service and `-migration` Job |
| `postgresql.instances` | `1` | Number of PostgreSQL instances in the cluster |
| `postgresql.storageSize` | `20Gi` | Persistent volume size per PostgreSQL instance |
| `postgresql.image.repository` | `ghcr.io/cloudnative-pg/postgresql` | CloudNativePG PostgreSQL image repository |
| `postgresql.image.tag` | `15.6` | CloudNativePG PostgreSQL image tag |
| `database-migration.image.repository` | `dsccadminch/statbot-db` | Migration job image repository |
| `database-migration.image.tag` | `sha-8768d41` | Migration job image tag |
| `database-migration.location` | `s3/jonasmorin/diffusion/statbot_db/statbot.tar.gz` | S3 path (using the `s3` `mc` alias) to the `.tar.gz` backup |
| `s3.endpoint` | `""` | S3 endpoint URL or hostname |
| `s3.accessKeyId` | `""` | S3 access key ID (stored in `s3-credentials`) |
| `s3.secretAccessKey` | `""` | S3 secret access key (stored in `s3-credentials`) |
| `s3.sessionToken` | `""` | Optional S3 session token (stored in `s3-credentials`) |
| `env.DB_PORT` | `"5432"` | PostgreSQL port |
| `env.DB_SCHEMA` | `"experiment"` | Schema ensured after restore |
| `env.DB_USERNAME` | `"postgres"` | PostgreSQL superuser username |
| `env.DB_PASS` | `""` | PostgreSQL superuser password |
| `env.DB_DATABASE` | `"statbot"` | Target database name to create and restore |

> **Note:** `env.DB_HOST` in `values.yaml` is ignored by the Helm Job, which always targets `{{ .Values.postgresql.clusterName }}-rw`.
