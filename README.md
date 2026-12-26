# Portable developer environment

One command sets up a software-development machine on Manjaro, Arch, Ubuntu, Debian, or Windows 11 with WSL2. The installer detects the OS, installs missing tools at current stable or LTS versions, and leaves existing settings in place.

## What gets installed

**Development tools:** Git, git-delta, GitHub CLI, AWS CLI, Zsh, C/C++ build tools, PostgreSQL client libraries, Node.js LTS via NVM, pnpm, Yarn, TypeScript, ts-node, Prisma, Angular CLI, Vercel CLI, Wrangler, Python 3, Poetry, virtualenv, and an isolated FastAPI/Uvicorn environment.

**Desktop apps:** Visual Studio Code, Grok Build (formerly Cursor), DBeaver Community, Google Chrome, Postman, and Docker Desktop where supported.

**Databases on demand:** PostgreSQL, MongoDB, and Redis through Docker Compose. They stay off until you start them.

On Windows, desktop apps install on the host and the development toolchain installs inside WSL2.

## Quick start

From a checkout of this repository:

```bash
./bootstrap.sh
```

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force
.\setup.ps1
```

Preview or inspect without changing the machine:

```bash
./bootstrap.sh --dry-run
./bootstrap.sh doctor
```

```powershell
.\setup.ps1 -DryRun
.\setup.ps1 -Doctor
```

Upgrade managed tools only when you ask:

```bash
./bootstrap.sh --update
.\setup.ps1 -Update
```

Editor extensions stay optional. Sign-in sync is the default; the previous extension list is available as a fallback:

```bash
./bootstrap.sh --extensions
.\setup.ps1 -Extensions
```

After a GitHub release is published, the same installer can be launched without cloning. Use the checksummed release assets from that tag; do not pipe an unverified script from `main`.

Linux / WSL:

```bash
curl -fsSL -o /tmp/dev-setup-install.sh https://github.com/MSami625/dotfiles/releases/download/v1.0.0/install.sh
bash /tmp/dev-setup-install.sh
```

Windows PowerShell:

```powershell
Invoke-WebRequest https://github.com/MSami625/dotfiles/releases/download/v1.0.0/setup.ps1 -OutFile $env:TEMP\setup.ps1
powershell -ExecutionPolicy Bypass -File $env:TEMP\setup.ps1
```

If `setup.ps1` is downloaded by itself, it fetches the checksummed release bundle before installing.

Those release URLs work only after `v1.0.0` is published. Until then, run the checkout commands above. Publishing is a separate step from implementation and testing.

## Everyday use

Open a new terminal after the first install.

```bash
dev doctor
dev update
dev db start          # start PostgreSQL, MongoDB, and Redis
dev db start postgres
dev db url
dev db status
dev db stop
dev db reset          # delete database volumes after confirmation
dev clean             # remove temp downloads and incomplete extracts
dev uninstall         # remove managed shell blocks and installer files
```

Default local ports are 5432, 27017, and 6379 on localhost. Credentials are generated in `~/.config/dev-setup/db.env`. Databases stay stopped until you start them. `dev uninstall` leaves distro packages, Docker, NVM, and GUI apps in place.

## Tested systems

Container tests cover the Linux CLI toolchain on:

- Manjaro and Arch Linux, x86_64
- Ubuntu 26.04, x86_64
- Debian 13, x86_64

Ubuntu 24.04 and Debian 12 use the same apt path and are accepted, but they are not in the current container matrix. Windows 11 with WSL2 is supported by the PowerShell installer.

## Tests

```bash
./tests/unit/run.sh
./tests/docker/run.sh
./tests/docker/run.sh manjaro
./tests/compose/run.sh
```

On Windows, parse and mock checks:

```powershell
./tests/windows/Test-Setup.ps1
```

`tests/docker/run.sh` starts disposable Manjaro, Arch, Ubuntu, and Debian containers, runs the real installer twice, then deletes the containers. The Linux tests do not cover desktop apps, Docker Desktop, or WSL2 integration.

## Host verification checklist

These checks need a real desktop or Windows machine. They remain unverified until exercised on that host:

- Launch VS Code, Grok Build, DBeaver Community, Chrome, and Postman
- Confirm Docker Desktop starts, KVM is available on Linux, and Compose works
- Confirm `dev db start` brings up PostgreSQL, MongoDB, and Redis
- On Windows 11, complete any restart, create the WSL user if asked, and re-run `.\setup.ps1`
- Open a Linux project in VS Code through Remote - WSL
- After `v1.0.0` is published, run the two release one-liners above

## Add a tool

1. Add an entry to `config/tools.json`.
2. If it is a distro package, set the `apt` and `pacman` names.
3. If it is a Windows desktop app, set the WinGet ID.
4. Re-run the installer.

## Recovery

- Re-run the same command after a network failure, Windows restart, or WSL user creation.
- If Docker Desktop was installed, launch it and accept the license.
- On Manjaro or Arch, Docker Desktop is experimental. Confirm that prompt only if you want Desktop; otherwise the installer uses Docker Engine.
- On Linux Engine installs, log out and back in after being added to the `docker` group.
- Sign in to VS Code, Grok Build, GitHub CLI, AWS CLI, Chrome, Postman, and Docker Desktop yourself. The installer does not import credentials.

## Packaging

```bash
./scripts/package-release.sh
```

This writes `dist/dev-setup-1.0.0.tar.gz` and a SHA-256 checksum. Publishing the release is a separate step.
