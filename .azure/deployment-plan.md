# Deployment Plan — Hospital Appointments API

**Status:** `Validated`
**Created:** 2026-08-18
**Mode:** MODIFY — the PostgreSQL server already exists and must be reused, not recreated.

---

## 1. Workspace Analysis

| Item | Value |
|---|---|
| Repository | `github.com/svamnpent/gestioncitashospital` (public) |
| Working branch | `feature/appointments-domain-azure-postgres` |
| Deploy branch | `main` |
| Component | `api/` — Spring Boot 4.1, Java 21, Maven |
| Container | `api/Dockerfile` — multi-stage (Maven build → JRE Alpine), non-root, port 8080 |
| Health probe | `/actuator/health/readiness` (already exposed) |
| Existing infra | `psql-hospital-appointments-969c1f` in `rg-hospital-appointments` |

## 2. Requirements

- Capstone course project; low traffic, demo-driven usage.
- Deploy from the container image, not by uploading JARs.
- Automatic deployment on push to `main`.
- Cost kept minimal; billed against subscription credits.
- No credentials in the repository.

## 3. Codebase Scan

| Aspect | Finding |
|---|---|
| Entities | `Patient`, `Doctor`, `Appointment` (JPA, `ddl-auto: update`) |
| Config | Profile `azure`; reads `DB_URL`, `DB_USERNAME`, `DB_PASSWORD` from environment |
| Endpoints | Actuator only — no REST controllers yet |
| Tests | H2 in-memory; run offline |
| Local tooling | **azd NOT installed. Docker NOT installed.** |

## 4. Recipe Selection

**Selected: Bicep + GitHub Actions** (not AZD).

Rationale: `azd` and Docker are both absent locally. The AZD recipe would require installing two tools and a local Docker daemon to build images. Building the image with `az acr build` inside the GitHub runner removes both dependencies — nothing needs to be installed on the developer machine, and the same path runs identically in CI.

## 5. Architecture

| Component | Azure Service | SKU / Notes |
|---|---|---|
| Image registry | Azure Container Registry | Basic — ~USD 5/month |
| Runtime | Azure Container Apps | Consumption, scale-to-zero, min replicas 0 |
| Environment | Container Apps Environment | Requires a Log Analytics workspace |
| Logs | Log Analytics workspace | Pay-per-GB; negligible at this volume |
| Database | **Existing** PostgreSQL Flexible Server | Reused as-is — not managed by this template |
| Region | Brazil South | Same as the database, avoids cross-region latency |

### Identity and secrets

- Container App pulls from ACR via **system-assigned managed identity** with the `AcrPull` role — ACR admin user stays disabled.
- `DB_PASSWORD` is stored as a **Container App secret**, injected as an environment variable. It is never written to the repo or to Bicep parameter files.
- GitHub Actions authenticates through **OIDC federated credentials** — no long-lived Azure secret in GitHub. `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID` are stored as Actions *variables* (non-sensitive).

### Required change to existing infrastructure

Container Apps egress uses dynamic IPs, so the current IP-pinned firewall will reject it. A rule allowing Azure-internal services (`0.0.0.0`) must be added to the PostgreSQL server. This widens access from "one IP" to "any Azure service, still password-and-TLS protected" — a deliberate trade-off recorded here.

## 6. Execution Steps

**Completed during preparation:**

- [x] Registered `Microsoft.App`, `Microsoft.ContainerRegistry`, `Microsoft.OperationalInsights`.
- [x] `infra/main.bicep` authored and compiled clean (`az bicep build`, exit 0).
- [x] `infra/main.parameters.json` authored — carries no secret.
- [x] Entra app `github-hospital-appointments-deploy` (`c9c193a0-6641-47ac-aa17-2f952112b9a7`) created, federated credential bound to `repo:svamnpent/gestioncitashospital:ref:refs/heads/main`, granted Contributor on `rg-hospital-appointments`.
- [x] PostgreSQL firewall rule `AllowAzureServices` (0.0.0.0) added.
- [x] `.github/workflows/deploy.yml` authored; YAML parses.
- [x] Repository variables `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `DB_URL` and secret `DB_PASSWORD` set.

**Remaining (owned by azure-deploy):**

1. Register providers: `Microsoft.App`, `Microsoft.ContainerRegistry`, `Microsoft.OperationalInsights`.
2. Author `infra/main.bicep` + `infra/main.parameters.json` (ACR, Log Analytics, Container Apps Environment, Container App).
3. Create the Entra app registration with a federated credential scoped to `svamnpent/gestioncitashospital` on `main`, and grant it Contributor on `rg-hospital-appointments`.
4. Add the `0.0.0.0` firewall rule to the PostgreSQL server.
5. Author `.github/workflows/deploy.yml`: `az acr build` → `az containerapp update`.
6. Set Actions variables and the `DB_PASSWORD` secret in the repository.
7. Hand off to **azure-validate**.

### Estimated added cost

~USD 5/month (ACR Basic). Container Apps stays within the monthly free grant at this traffic level; Log Analytics ingestion is negligible. The existing database continues at ~USD 13-15/month.

### Out of scope

REST controllers, Flyway migrations, and a staging environment. `ddl-auto: update` remains in charge of the schema.

## 7. Validation Proof

**Recipe:** Bicep. Validated 2026-08-18 against subscription `d7518bc1-27fd-40f1-b6b0-7a5ca3d869a3`, resource group `rg-hospital-appointments`.

- [x] 1. Core Validation — see results below
- [x] 2. Linting — `az bicep lint --file infra/main.bicep` → exit 0, no findings
- [x] 3. RBAC / OIDC verification — see results below

### Results

| Check | Command | Result |
|---|---|---|
| Azure CLI installed | `az version` | PASS |
| Authenticated | `az account show` | PASS — Azure subscription 1 |
| Bicep compiles | `az bicep build --file infra/main.bicep` | PASS — exit 0 |
| Template valid | `az deployment group validate` | PASS — provisioningState `Succeeded`, errors `null` |
| What-if preview | `az deployment group what-if` | PASS — 6 to create, 0 to delete, 1 ignored |
| Lint | `az bicep lint` | PASS — no findings |
| Federated credential | `az ad app federated-credential list` | PASS — subject `repo:svamnpent/gestioncitashospital:ref:refs/heads/main` |
| RBAC scope | `az role assignment list` | PASS — Contributor, scoped to `rg-hospital-appointments` only |

### What-if detail

```
+ Microsoft.ManagedIdentity/userAssignedIdentities/id-hospital-appointments
+ Microsoft.ContainerRegistry/registries/acrhospitalappointments
+ Microsoft.ContainerRegistry/.../roleAssignments/38c84880-...   (AcrPull)
+ Microsoft.OperationalInsights/workspaces/log-hospital-appointments
+ Microsoft.App/managedEnvironments/cae-hospital-appointments
+ Microsoft.App/containerApps/ca-hospital-appointments
* Microsoft.DBforPostgreSQL/flexibleServers/psql-hospital-appointments-969c1f   (Ignore)

Resource changes: 6 to create, 1 to ignore.
```

The existing database is reported as **Ignore**, confirming the template neither modifies nor
replaces it.

### Known deviation

`validate-deployment.sh` could not be used end-to-end for two reasons, both external to this
template:

1. On macOS bash 3.2 the script aborts with `SUB_ARGS[@]: unbound variable` unless
   `--subscription` is passed — an unguarded empty-array expansion under `set -u`.
2. The script cannot forward the `dbUrl` and `dbPassword` parameters, which are deliberately
   absent from `main.parameters.json` so no credential is committed.

The underlying commands (steps 4 and 5) were therefore run directly with those parameters
supplied from the local `.env`. Results are recorded above.
