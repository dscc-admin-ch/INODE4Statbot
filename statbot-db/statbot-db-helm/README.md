# Statbot DB Helm Chart

This Helm chart handles the deployment of the **Statbot Database** component for the `INODE4Statbot` project on Kubernetes clusters (such as OpenShift or standard K8s environments like SSP Cloud/Onyxia).

---

## Prerequisites

* **Kubernetes Cluster** (v1.20+)
* **Helm** (v3.0+)
* Persistent Volume provisioner support in your cluster (for database storage persistence)

---

## Chart Structure

```text
statbot-db-helm/
├── Chart.yaml          # Chart metadata (name, version, description)
├── values.yaml         # Default configuration values and parameters
└── templates/          # Kubernetes resource templates
    ├── deployment.yaml # Database application deployment definition
    ├── service.yaml    # Internal cluster networking service
    └── pvc.yaml        # Persistent Volume Claim for database storage

```

---

## Installation

### 1. Add or Clone the Repository

Navigate into your Helm charts directory or fetch the chart source.

### 2. Install the Chart

To install the chart with the release name `statbot-db-release`:

```bash
helm install statbot-db-release ./statbot-db-helm

```

To override default values (such as resource allocations or password configurations), you can pass them using a custom values file or via `--set` arguments:

```bash
helm install statbot-db-release ./statbot-db-helm \
  --set persistence.size=20Gi

```

---

## Upgrading

To upgrade an existing release:

```bash
helm upgrade statbot-db-release ./statbot-db-helm

```

---

## Uninstallation

To uninstall/delete the `statbot-db-release` deployment:

```bash
helm uninstall statbot-db-release

```

> **Note:** Depending on your persistent volume reclaim policy, deleting the chart may or may not automatically delete the underlying database storage volume. Double-check your PVC status if data retention is required.

---

## License

This project is licensed under the terms specified in the main [INODE4Statbot Repository](https://github.com/dscc-admin-ch/INODE4Statbot).