# Changelog

All notable changes to this workshop demo are documented here.

## [Unreleased]

### Added

- `setup-rpm.yml` installs native PostgreSQL 18 from RHEL AppStream and pgAdmin
  from the upstream web RPM. The workshop seeds the database on the host first.
- `migrate-rpm-to-container.yml` uses `community.postgresql.postgresql_db` to
  dump the native database, replacing any previous archive. It disables the
  native services only after the dump succeeds. UBI restores the archive on
  first boot; the hardened pod reuses the same PostgreSQL data directory. The
  native cluster is kept for rollback.
- The runbook explains how to verify the migrated rows in pgAdmin's Query Tool
  and how to roll back to the original RPM stack.

## [2026-12-21]

### Added

- Local image builds (`build-ubi.yml`, `build-hardened.yml`) with Containerfiles under
  `postgres/` and `pgadmin/` — no private registry or registry token file.
- Public GitHub repo [astolzen/rhel-architecture-demo](https://github.com/astolzen/rhel-architecture-demo)
  under AGPL-3.0.

### Fixed

- `create-*-pod.yml`: use `pull: never` (containers.podman rejects `pull: false`).
- Hardened PostgreSQL pinned to `hi/postgresql:18` so shared `pgdata` from the UBI
  (PostgreSQL 18) stack remains compatible (`latest` had moved to 19).
- Hardened pgAdmin: launch with `python3` + build-time `/opt/pgadmin/PYTHONPATH`
  (hi/python has no `/usr/bin/env` / shell; hardcoded 3.14 paths broke on 3.15).
- `configure-pgadmin.yml`: pass `PYTHONPATH` from `/opt/pgadmin/PYTHONPATH` when
  present so `setup.py load-servers` works on hardened (imports `typer`, etc.).
- `build-hardened.yml`: `force: true` / `force_rm` so Containerfile fixes are not
  skipped by image cache.

### Changed

- Lab docs clone from GitHub into `~/demo`; demo passwords remain workshop defaults
  (`app` / `workshop`).
