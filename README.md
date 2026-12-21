# RHEL Architecture Demo — Ansible (on the lab VM)

Official Part 2 live demo: **rootless Podman** driven by **Ansible on the same
RHEL 10 lab machine**. Participants need nothing installed on their laptop
beyond an SSH/console session into the VM.

**Public repo:** https://github.com/astolzen/rhel-architecture-demo  
**License:** [AGPL-3.0](LICENSE)

Playbooks use `hosts: localhost` / `connection: local`. Only `vm_prep.yml` uses
`become` (sudo). No inventory file. No separate lab user. No private registry
or token file — images are **built on the VM** and tagged under `localhost/…`.

Native modules only (`containers.podman`, `community.postgresql`,
`ansible.posix.firewalld`, `ansible.builtin.*`). No `shell` / `command` tasks.

## Lab setup (on the RHEL 10 VM)

### 1. Empty RHEL 10 VM + passwordless sudo

Create a user that can escalate without a password, e.g. in `/etc/sudoers.d/lab`:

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
| `build-ubi.yml` | no | Build local UBI Postgres + pgAdmin images |
| `create-ubi-pod.yml` | no | UBI Postgres + pgAdmin pod |
| `configure-pgadmin.yml` | no | Register workshop DB in pgAdmin (UBI **and** hardened) |
| `seed-demo-db.yml` | no | Schema/table/rows in running Postgres |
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

```bash
cd ~/demo
ansible-galaxy collection install -r requirements.yml
ansible-playbook vm_prep.yml

ansible-playbook build-ubi.yml
ansible-playbook create-ubi-pod.yml
ansible-playbook configure-pgadmin.yml
ansible-playbook seed-demo-db.yml
# → http://<vm>:8080  — open Servers → Workshop PostgreSQL → appdb

ansible-playbook delete-ubi-pod.yml
ansible-playbook build-hardened.yml
ansible-playbook create-hardened-pod.yml
ansible-playbook configure-pgadmin.yml
# → same pgAdmin login, same preconfigured server, same rows

ansible-playbook delete-hardened-pod.yml
```

## Credentials

Workshop defaults only — **not for production**.

| | |
|--|--|
| PostgreSQL | user `app` / password `workshop` / database **`appdb`** |
| pgAdmin login | `admin@example.com` / `workshop` |
| Ports | Postgres `5432`, pgAdmin host `8080` → container `5050` |
| Data | `~/workshop-demo/data/pgdata` |

`configure-pgadmin.yml` pre-registers **Workshop PostgreSQL** (Host=`localhost`,
database **`appdb`**, user `app`). After login you should see the server under
**Servers** — no manual connection dialog. Schema **`workshop`** lives inside
`appdb` (it is not the database name).

It works for **both** pgAdmin images: UBI (`workshop-pgadmin:ubi9`) and
hardened (`workshop-pgadmin:hi-python`). The playbook finds `setup.py` under
`/usr/local/...` or `/opt/pgadmin/...`, uses `python3` for pgpass permissions
(hardened has no `chmod`/`sh`), and sets `PYTHONPATH` from
`/opt/pgadmin/PYTHONPATH` when that marker exists (hardened image).

See [CHANGELOG.md](CHANGELOG.md) for recent fixes.

## Teaching point

Deleting the pod removes containers — **not** the host volume. Rolling forward to
hardened images reuses the same directory, so the demo database is unchanged.
Create playbooks do not force `mode` on `pgdata` after the first `:U` mount
(ownership becomes the container UID). Everything runs in **userspace** as the
logged-in lab user (rootless Podman).

To wipe lab data after `:U` mounts, delete inside the user namespace, e.g.
`podman unshare rm -rf ~/workshop-demo` (plain `rm` may hit permission errors).
