# Intent: molecule tests for the keenetic role

## Problem

The role has lint in CI (yamllint, ansible-lint), but its tasks never run in CI. The only
way to execute them is a deploy to a live router. A regression in the bootstrap (SSH port,
root password, dropbear), the Entware packages, the xray install or the PXE setup is found
on the router that proxies a whole LAN. The flyoverhead collections now run molecule in
GitHub Actions; this role should too.

## Outcome

- Molecule scenarios run converge, an idempotence pass and verify against a simulated
  Keenetic router in GitHub Actions, on free runners.
  - **The simulated router:** a Debian arm64 container with Entware (`aarch64-k3.10`, the
    real routers' feed) under `/opt` and Entware's dropbear as the SSH server.
  - **Runner:** GitHub's free `ubuntu-24.04-arm` runner, so `opkg print-architecture`
    reports `aarch64` as on the routers.
- **Scenarios by feature:**
  - **base:** connect (SSH port, root password, dropbear config and keys), Entware
    packages, repos and cron;
  - **xray:** preflight, binary install, config, geofiles, netfilter hook, init script
    and the service state;
  - **pxe:** tftpd, the HTTP server, loaders, menu and the DHCP boot fields.
- Verify checks the result on the container: installed packages, file contents and modes,
  the init scripts' `status`, the DHCP boot fields, and that xray runs with its netfilter
  rules in place.
- KeeneticOS itself is mocked, and the README says so:
  - **`ndmc`:** a fake that keeps a running config in a file and supports
    `show running-config`, `ip dhcp pool <name> <verb> <value>` and
    `system configuration save`;
  - **the RCI API:** a fake on loopback port 79 answering `/rci/ip/http` with the JSON
    shape the preflight reads;
  - **the firmware's netfilter modules:** placeholder `.ko` files with `lsmod` and `insmod`
    shims, since the preflight, the init script and the hook only check and load them;
    the iptables rules themselves are real;
  - **the xray client profile:** a test profile on the controller, standing in for the
    one the xray server role generates.
- Not tested, and listed in the README: real TPROXY interception (ndm never runs the
  netfilter hook), the KeeneticOS web UI and reboots, and mips routers.
- GitHub Actions runs only the changed scenarios on a pull request, and all of them on push
  to `main`, weekly and on manual dispatch, with the hardened selection script.
- A second converge that reports `changed` fails the job.

## Affected

- Repository `flyoverhead/keenetic`:
  - new `molecule/` (the standalone-role layout);
  - `ci.yml` and the selection script;
  - README, CHANGELOG and `meta`.
- No device harness to remove: `examples/` is documentation and stays.
- Role behaviour and variables don't change. A bug a test exposes is fixed here only if
  it's small; otherwise it's recorded and split out.

## Constraints

- Free plans and open-source tools only. Nothing touches a real router.
- Entware is installed in the test image with explicit, reviewed steps, never by piping a
  downloaded script into a shell.

## Open questions

- Unproven until the spike:
  - Entware's install and dropbear in a Debian arm64 container;
  - whether xray starts in the container with only `NET_ADMIN`.

## Links

- flyoverhead/server `docs/changes/2026-12-09-molecule-tests/` (SSH container harness)
- flyoverhead/macos `docs/changes/2026-12-10-molecule-tests/`
