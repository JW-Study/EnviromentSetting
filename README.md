# EnviromentSetting

This repo is meant to be cloned onto a server and used to reproduce a local, user-space toolchain under `~/opt` (e.g., for McCARD environments).

## What it installs

- OpenMPI 4.1.6 (user-space install under `~/opt/mpi/openmpi-4.1.6`)
- MPICH 4.3.2 (user-space install under `~/opt/mpi/mpich-4.3.2`)
- CPython 3.10.5 (user-space install under `~/opt/python/python-3.10.5`)

## Quick start

```bash
git clone <YOUR_GITHUB_REPO_URL> ~/opt
cd ~/opt

# Optional: install build prerequisites (requires sudo)
./scripts/bootstrap_mpi.sh --install-packages
./scripts/bootstrap_python.sh --install-packages

# Build + install
./scripts/bootstrap_mpi.sh
./scripts/bootstrap_python.sh

# Use
source env/mpi-openmpi.sh
source env/python-3.10.5.sh
```

## Make it available in every shell

Add the lines below to `~/.bashrc` (or `~/.bash_profile` depending on your setup):

```bash
source "$HOME/opt/env/mpi-openmpi.sh"
source "$HOME/opt/env/python-3.10.5.sh"
```

## Notes

- The bootstrap scripts download upstream tarballs and verify SHA256 before building.
- `mpi/`, `python/`, `build/`, and extracted sources under `src/` are intentionally not tracked in git.
