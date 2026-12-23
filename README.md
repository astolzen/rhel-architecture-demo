# RHEL Architecture Demo — Ansible (on the lab VM)

Official Part 2 live demo: **from `rpm install` to `podman run`**. Start with
native PostgreSQL and pgAdmin on a RHEL 10 lab VM, migrate to rootless Podman on
UBI, then switch to hardened images without losing the demo data. Ansible runs
on the VM; all you need on your laptop is SSH and a browser.

**Public repo:** https://github.com/astolzen/rhel-architecture-demo  
**License:** [AGPL-3.0](LICENSE)

Playbooks use `hosts: localhost` / `connection: local`. `vm_prep.yml`,
`setup-rpm.yml`, and `migrate-rpm-to-container.yml` use sudo for host and service
changes. Run Ansible as your normal lab user, not with `sudo ansible-playbook`.
No inventory file or private registry is needed. Images are built on the VM and
tagged under `localhost/…`.

## Lab setup (on the RHEL 10 VM)

### 1. Dedicated RHEL 10 x86_64 VM + passwordless sudo

Enable the current RHEL 10 AppStream repository (it supplies `postgresql18-server`).
The native pgAdmin phase uses the signed upstream `pgadmin4-web` RPM under
Apache. This demo configures the VM's PostgreSQL and Apache services; don't run
it on a shared server. Create a user that can escalate without a password,
e.g. in `/etc/sudoers.d/lab`:

```text
youruser ALL=(ALL) NOPASSWD: ALL
```

### 2. Install Ansible and Git

```bash
sudo dnf install -y ansible-core git
```

### 3. Clone this repo into `~/demo`

```bash
git clone https://github.com/astolzen/rhel-architecture-demo.git ~/demo
```

### 4. Install Ansible Galaxy collections

```bash
cd ~/demo
ansible-galaxy collection install -r requirements.yml
```

### 5. One-time host prep

```bash
cd ~/demo
ansible-playbook vm_prep.yml
```

`vm_prep.yml` (with sudo where needed):

- installs container-tools, Cockpit, cockpit-podman, python3-psycopg2
- enables `podman.socket` and `cockpit.socket`
- opens firewall **TCP 8080** (pgAdmin)
- enables systemd lingering for your user (rootless Podman)

Cockpit: `https://<vm-hostname>:9090`

Base layers for the builds come from `registry.access.redhat.com` (UBI / Hardened
Images). A subscribed RHEL lab VM can normally pull those without extra registry
credentials.

## Playbooks

| Playbook | Become | Action |
|----------|--------|--------|
| `vm_prep.yml` | yes | Host prep |
| `setup-rpm.yml` | yes | Install and configure native PostgreSQL 18 and pgAdmin |
| `seed-demo-db.yml` | no | Add the demo table and rows (run in the RPM phase) |
| `migrate-rpm-to-container.yml` | yes | Stage a verified dump, then stop and disable the native services |
| `build-ubi.yml` | no | Build local UBI Postgres + pgAdmin images |
| `create-ubi-pod.yml` | no | Start the UBI pod and restore the staged dump on first boot |
| `configure-pgadmin.yml` | no | Register workshop DB in containerized pgAdmin (UBI **and** hardened) |
| `delete-ubi-pod.yml` | no | Remove UBI pod (**keeps** pgdata) |
| `build-hardened.yml` | no | Build local hardened Postgres + pgAdmin images |
| `create-hardened-pod.yml` | no | Hardened stack on the **same** volume |
| `delete-hardened-pod.yml` | no | Remove hardened pod (**keeps** pgdata) |

Shared defaults: `group_vars/all.yml`.  
Containerfiles: `postgres/` and `pgadmin/`.  
Data directory: **`~/workshop-demo/data/pgdata`**.

Local image tags:

| Image | Tag |
|-------|-----|
| UBI PostgreSQL | `localhost/workshop-postgres:18-ubi10` |
| UBI pgAdmin | `localhost/workshop-pgadmin:ubi9` |
| Hardened PostgreSQL | `localhost/hi-postgresql:latest` (built from `hi/postgresql:18`) |
| Hardened pgAdmin | `localhost/workshop-pgadmin:hi-python` |

Hardened Postgres is pinned to **major 18** so it can reuse the UBI `pgdata`
volume (UBI workshop image is also PostgreSQL 18). `hi/postgresql:latest` may
track a newer major and would refuse the existing data directory.

## Demo sequence

Run these from `~/demo` after `vm_prep.yml`.

### 1. Install and seed the native RPM stack

```bash
ansible-playbook setup-rpm.yml
ansible-playbook seed-demo-db.yml
```

Open `http://<vm>:8080/pgadmin4/`. Use the Query Tool instructions below, then
add a row that was **not** created by the seed playbook. In the Query Tool, run:

```sql
INSERT INTO workshop.demo_customers (id, company, rhel_host, note)
VALUES (99, 'Migration checkpoint', 'rpm-host', 'Created before Podman')
ON CONFLICT (id) DO NOTHING;
```

Run the `SELECT` again and check for row `99` before moving on.

### 2. Migrate from RPM to UBI

Stop making edits in pgAdmin before running the migration. The dump is a
point-in-time snapshot; writes after the snapshot aren't copied.

```bash
ansible-playbook migrate-rpm-to-container.yml
ansible-playbook build-ubi.yml
ansible-playbook create-ubi-pod.yml
ansible-playbook configure-pgadmin.yml
```

Open `http://<vm>:8080/` (no `/pgadmin4/` suffix) and verify that row `99` is
still there. **Do not reseed**: the rows should come from the RPM dump.

### 3. Switch from UBI to hardened images

```bash
ansible-playbook delete-ubi-pod.yml
ansible-playbook build-hardened.yml
ansible-playbook create-hardened-pod.yml
ansible-playbook configure-pgadmin.yml
```

Open `http://<vm>:8080/` and run the same query. The hardened image uses the
existing container data directory; it doesn't restore the dump again.

```bash
ansible-playbook delete-hardened-pod.yml
```

### Check the rows in pgAdmin

1. Sign in with the workshop credentials below. Expand **Servers → Workshop
   PostgreSQL → Databases**.
2. Right-click **appdb**, choose **Query Tool**, and run the following SQL using
   the toolbar's **Execute** button (or F5). The rows appear under **Data Output**.

   ```sql
   SELECT * FROM workshop.demo_customers ORDER BY id;
   ```

When native pgAdmin prompts for the PostgreSQL password, enter `workshop`.
After inserting row `99`, clear the editor or select only the `SELECT` statement
to rerun it.

### What the migration copies

- `scripts/stage-rpm-db.sh` creates `~/workshop-demo/data/pgdata` for the container
  and uses PostgreSQL 18's `pg_dump` to read `appdb` through the native Unix
  socket. It verifies the custom-format archive and publishes it as
  `~/workshop-demo/data/migration/appdb.dump` (mode `0600`). The dump is next to
  `pgdata`, not inside it, because `initdb` requires an empty directory.
- If a dump is already staged or `pgdata` is nonempty, the script refuses to
  overwrite anything. The playbook only stops and disables `httpd.service` and
  `postgresql.service` after staging succeeds. It leaves the RPMs, the native
  cluster at `/var/lib/pgsql/data`, and native pgAdmin configuration intact.
- On UBI's first boot, Podman mounts the archive read-only. PostgreSQL creates a
  new cluster and restores the database in one transaction as `app`, without
  copying source role ownership or grants. PostgreSQL doesn't listen on TCP
  until the restore finishes. If initialization fails, inspect `podman logs postgres`;
  don't continue to hardened with an incomplete cluster. Before retrying, remove
  the UBI pod and move the failed **container** `pgdata` directory aside with
  `podman unshare mv ~/workshop-demo/data/pgdata ~/workshop-demo/data/pgdata.failed`
  (choose an unused destination). Keep the verified dump and rerun UBI creation.

### Roll back to the native stack

Delete the active pod with `delete-ubi-pod.yml` or `delete-hardened-pod.yml` to
free the ports, then run:

```bash
sudo systemctl enable --now postgresql.service httpd.service
```

Reopen `http://<vm>:8080/pgadmin4/` and run the same query. The original database
is still there. This is a rollback to the RPM copy, not a reverse migration:
changes made only in the container are not copied back. If cutover was interrupted
*after* staging, check both service states before continuing; to resume after a
successful dump, stop and disable both native services without restaging.

## Credentials

Workshop defaults only — **not for production**.

| | |
|--|--|
| PostgreSQL | user `app` / password `workshop` / database **`appdb`** |
| pgAdmin login | `admin@example.com` / `workshop` |
| Ports | Postgres `5432`, pgAdmin host `8080` → container `5050` |
| Data | `~/workshop-demo/data/pgdata` |

`setup-rpm.yml` and `configure-pgadmin.yml` pre-register **Workshop PostgreSQL**
(Host=`localhost`, database **`appdb`**, user `app`). After login you should see
it under **Servers** — no manual connection dialog. Schema **`workshop`** lives inside
`appdb` (it is not the database name).

`configure-pgadmin.yml` works for **both** pgAdmin images: UBI (`workshop-pgadmin:ubi9`) and
hardened (`workshop-pgadmin:hi-python`). The playbook finds `setup.py` under
`/usr/local/...` or `/opt/pgadmin/...`, uses `python3` for pgpass permissions
(hardened has no `chmod`/`sh`), and sets `PYTHONPATH` from
`/opt/pgadmin/PYTHONPATH` when that marker exists (hardened image).

See [CHANGELOG.md](CHANGELOG.md) for recent fixes.

## Teaching point

RPM → UBI moves a logical snapshot into a new PostgreSQL cluster. UBI → hardened
reuses that cluster's data directory: deleting the pod removes containers, **not**
the persistent data.
Create playbooks do not force `mode` on `pgdata` after the first `:U` mount
(ownership becomes the container UID). The container stages run as the logged-in
lab user (rootless Podman); the RPM phase uses system services.

To repeat the migration from RPM, first remove any active pod and move the
previous `~/workshop-demo/data` directory aside (both `pgdata` and the staged
archive must be clear). If you instead want to delete the container-side lab
files, use `podman unshare rm -rf ~/workshop-demo` after removing the pod.
After `:U` mounts, plain `rm` may hit permission errors. This doesn't touch the
RPM database.
