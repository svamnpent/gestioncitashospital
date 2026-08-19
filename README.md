# Hospital Appointments

Capstone course project — a hospital appointment management system.

- **`api/`** — REST backend built with Spring Boot 4.1 (Java 21, Maven)
- **`frontend/`** — web client (pending)
- **`doc/`** — course documentation

---

## Database

The project uses **PostgreSQL hosted on Azure**. There is no local database: the
application always connects to the Azure server, both during development and for demos.

| Item | Value |
|---|---|
| Resource group | `rg-hospital-appointments` |
| Region | Brazil South (closest to Peru) |
| Service | Azure Database for PostgreSQL **Flexible Server** |
| SKU | `Standard_B1ms` — Burstable, 1 vCore, 2 GB RAM |
| Storage | 32 GB (service minimum) |
| Version | PostgreSQL 17 |
| Database | `hospital_appointments` |
| Admin user | `appointments_admin` |
| Access | Public endpoint, firewall-restricted to the developer's IP |

This is the cheapest configuration the service offers (~USD 13-15/month), billed against
the subscription credits.

### Credentials

Credentials are **never** stored in this repository. They live in a local `.env` file,
which is listed in `.gitignore`. Use `.env.example` as the template:

```bash
cp .env.example .env   # then fill in the real values
```

The application reads `DB_URL`, `DB_USERNAME` and `DB_PASSWORD` from the environment.

---

## Getting started

Requirements: JDK 21, and the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli)
only if you need to administer the server.

```bash
set -a && source .env && set +a
cd api && ./mvnw spring-boot:run
```

The API starts on port 8080.

To run the tests — they use in-memory H2, so they need no network access and spend no
credits:

```bash
cd api && ./mvnw test
```

---

## Spring configuration

```
api/src/main/resources/
├── application.yml          # shared: pool, JPA, time zone. Default profile: azure
└── application-azure.yml    # Azure connection through environment variables
api/src/test/resources/
└── application.yml          # in-memory H2, tests only
```

`open-in-view` is disabled as a performance best practice, and the connection string must
use `sslmode=require` — Azure rejects non-TLS connections.

---

## Administering the server

Sign in first (the session expires after 90 days of inactivity; `AADSTS700082` means you
need to sign in again):

```bash
az login --tenant b5538360-5b52-419b-a3fe-f5af68bf4607
```

Throughout the commands below, `<server>` is the server name, which you can look up with:

```bash
az postgres flexible-server list -g rg-hospital-appointments -o table
```

### Cost control

The server consumes credits while running, even when idle. Stop it when you are not
working on the project — only storage is billed while stopped (~USD 4/month), and Azure
restarts it automatically after 7 days.

```bash
az postgres flexible-server stop  -g rg-hospital-appointments -n <server>
az postgres flexible-server start -g rg-hospital-appointments -n <server>
```

### Switching networks

The firewall only allows the IP you had when the server was created. From another network
(university, home, a café) connections fail with a timeout. Authorise the new IP:

```bash
MY_IP=$(curl -s https://api.ipify.org)
az postgres flexible-server firewall-rule create \
  -g rg-hospital-appointments -n <server> \
  --rule-name "$(whoami)-$(date +%Y%m%d)" \
  --start-ip-address "$MY_IP" --end-ip-address "$MY_IP"
```

### Resetting the password

```bash
az postgres flexible-server update -g rg-hospital-appointments -n <server> \
  --admin-password '<new-password>'
```

Then update `.env` with the new value.

### Tearing everything down

Once the course is over, this deletes the server and all its data permanently:

```bash
az group delete --name rg-hospital-appointments --yes
```

### Connecting with a SQL client

Host `<server>.postgres.database.azure.com`, port `5432`, database
`hospital_appointments`, user `appointments_admin`, **SSL required** (`require` mode).
