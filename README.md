# INODE4Statbot (Statbot.SWISS)

**INODE4Statbot** is a natural-language-to-SQL (NL2SQL) application for querying Swiss statistical datasets. It combines a React frontend, a Flask/Gunicorn backend with table ranking and LLM-powered SQL generation, a PostgreSQL database restore pipeline, and Helm charts for Kubernetes/Onyxia deployment.

---

## Repository Structure

```text
.
├── docker-compose.yml          # Local Docker Compose setup (API + UI)
├── statbot-api/                # Flask/Gunicorn backend (table selection, NL2SQL, SQL execution)
├── statbot-ui/                 # React frontend served via Nginx (port 2000, proxies /api -> api:5000)
├── statbot-db/                 # PostgreSQL backup-restore Docker image & CloudNativePG Helm chart
├── statbot-helm/               # Umbrella Helm chart deploying UI, API, vLLM, and statbot-db
└── .github/workflows/
    ├── push_docker.yml         # Builds & pushes Docker images to Docker Hub
    └── push_charts.yml         # Publishes Helm charts to dscc-admin-ch/helm-charts

```

---

## Architecture Overview

1. **Frontend (`statbot-ui`)**: React application served by Nginx on port `2000`. All `/api` requests are reverse-proxied to `http://api:5000/api` (with a 3600s read timeout).
2. **Backend (`statbot-api`)**: Flask API running behind Gunicorn on port `5000`:
* Ranks candidate tables using BM25 (`tableselector.py`).
* Builds few-shot prompts using semantic similarity (Chroma + multilingual HuggingFace embeddings) and calls an OpenAI-compatible inference endpoint (`vllm_call.py`).
* Executes generated SQL queries in **read-only** mode against PostgreSQL (`server.py`).
* Persists user accounts, whitelist entries, and query/feedback logs in SQLite databases under `./userdata`.


3. **Database (`statbot-db`)**: Multi-stage Docker image (`postgres:16-bookworm` + MinIO `mc`) and CloudNativePG Helm chart that provisions PostgreSQL and restores a compressed `.tar.gz` database backup from S3. See [`statbot-db/README.md`](https://www.google.com/search?q=./statbot-db/README.md) for details.
4. **Umbrella Helm Chart (`statbot-helm`)**: Deploys `statbot-api` and `statbot-ui` (with Ingress) and optionally pulls two subcharts from `https://dscc-admin-ch.github.io/helm-charts`:
* `llm-serving` (alias `vllm`) — deploys a vLLM inference server when `vllm.enabled: true`.
* `statbot-db` (alias `db-deploy`) — deploys the CloudNativePG cluster and runs the DB migration job when `db-deploy.enabled: true`.



---

## Running Locally with Docker Compose

Create a `.env` file at the repository root with the LLM and database configuration:

```env
# LLM Inference
MODEL_NAME=<ModelName>
MODEL_PATH=<model_path>
INFERENCE_SERVER_URL=<Onyxia OpenAI-compatible URL or service>
DEPLOYED_LLM_TOKEN=<HF API or token>

# PostgreSQL Database
DB_HOST=<db_host>
DB_PORT=5432
DB_SCHEMA=experiment
DB_USERNAME=postgres
DB_PASS=<db_password>
DB_DATABASE=statbot

# UI
ADMIN_MAIL=admin@example.com

```

Start the services:

```bash
docker compose up --build

```

> **Note:** Ensure the build contexts in `docker-compose.yml` match `./statbot-api` and `./statbot-ui`, and that `DEPLOYED_LLM_TOKEN` is passed to the `api` service environment if your inference server requires authentication.

### Importing/Exporting User Data

Once the server is running, logs, whitelist entries, and user accounts are stored in `./userdata` (`backendlog.db` and `users.db`).

* To import existing data from a previous instance, place it in `./userdata` before startup.
* If starting fresh, create an `admin` account and password via the login screen after startup.

### Managing Access

User whitelist management and password resets are available in the browser at `http://<URL>/admin` (or by editing `./userdata/users.db` directly).

---

## Deploying on Kubernetes / Onyxia (Helm)

The umbrella chart in `statbot-helm/` deploys the full stack.

1. Clone this repository and adapt `statbot-helm/values.yaml` with your settings:
* **LLM backend**: Set `vllm.enabled: true` to deploy vLLM via the `llm-serving` subchart, or set `vllm.enabled: false` and configure `deployedllm.address`, `deployedllm.modelName`, and `deployedllm.accessToken`.
* **Database**: Set `db-deploy.enabled: true` to deploy CloudNativePG and restore the S3 backup (configure `db-deploy.s3.*` and `db-deploy.env.DB_PASS`), and point `api.env.DB_*` to the cluster service (`<clusterName>-rw`).
* **Ingress**: Set `ingress.hostname` (default: `statbot.lab.sspcloud.fr`).


2. Build chart dependencies and install:

```bash
helm dependency build ./statbot-helm/
helm upgrade --install statbot ./statbot-helm/

```

### UI Port & Nginx Configuration

The UI container listens on port `2000` (`statbot-ui/nginx.default.conf`) and proxies `/api` to the `api` Kubernetes Service on port `5000`:

```nginx
server {
    listen 2000 default_server;
    listen [::]:2000 default_server;

    root /usr/share/nginx/html;
    index index.html;

    location / {
        try_files $uri$uri/ /index.html =404;
    }

    location /api {
        proxy_pass http://api:5000/api;
        proxy_read_timeout 3600;
    }
}

```

---

## CI/CD Workflows

* **Docker Images (`.github/workflows/push_docker.yml`)**: Automatically builds and pushes `dsccadminch/statbot-ui`, `dsccadminch/statbot-api`, and `dsccadminch/statbot-db` to Docker Hub on pushes to `develop` (tagged by commit SHA) and on published GitHub releases (tagged by semver and `latest`).
* **Helm Charts (`.github/workflows/push_charts.yml`)**: Automatically publishes `statbot-helm/` (`charts/statbot`) and `statbot-db/statbot-db-helm/` (`charts/statbot-db`) to `dscc-admin-ch/helm-charts` on pushes to `release/**` and `hotfix/**` branches.

```