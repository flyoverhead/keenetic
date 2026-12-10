# Spec: molecule tests for the keenetic role

Intent: `intent.md` in this folder.

## Approach

Each scenario starts a fresh simulated router as a Docker container, then runs the role
against it over SSH, as against a real router. SSH is the point: `connect.yml` moves the
SSH port, falls back to the factory password and bootstraps Python with `raw`, and none of
that runs over a Docker connection.

The harness follows the flyoverhead/server pilot:
- containers on a dedicated Docker network with static addresses;
- a generated controller SSH key;
- create and destroy playbooks shared by every scenario;
- a controller container for local runs on macOS, which can't route to container
  addresses.

Rejected:
- **Docker connection:** skips the bootstrap and the SSH port move, the riskiest part of a
  first deploy.
- **Faking Entware with Debian packages:** the role installs from Entware feeds with
  `opkg`. Without real Entware, the package and init-script paths would be fiction.
- **An amd64 runner with Entware `x64-k3.2`:** `preflight.yml` requires `aarch64`, so the
  xray scenario couldn't run. GitHub's `ubuntu-24.04-arm` runner is free for public
  repositories.

Spike (2026-12-10, Debian 13 arm64 container on Apple Silicon):
- The Entware installer's steps complete, and `opkg print-architecture` reports
  `aarch64-3.10`.
- Entware's dropbear and `python3-light` install, and dropbear serves SSH on port 22.
- With only `NET_ADMIN`, the container accepts an iptables `TPROXY` rule, and xray 26.7.28
  starts with a TPROXY inbound.
- Docker Desktop builds TPROXY into the kernel, so it never shows in `lsmod`. That's why
  the module layer is shimmed (below).

### Test image (`molecule/utils/image/`)

`Dockerfile` from `debian:13`:
- **Debian packages:** `ca-certificates`, `wget`, `iproute2`, `iptables` and
  `python3-minimal`. Debian's Python serves only the RCI stub; the role bootstraps
  Entware's own `python3`.
- **Entware:** the installer's steps written out (no downloaded script runs):
  1. create `/opt/{bin,etc,lib/opkg,tmp,var/lock}`;
  2. fetch `opkg` and `opkg.conf` from `bin.entware.net/aarch64-k3.10/installer/`;
  3. `opkg update`;
  4. `opkg install entware-opt dropbear`;
  5. link `/opt/etc/{passwd,group,shells,shadow,gshadow}` to `/etc`.
- **The factory state of a new router:**
  - root's password is `keenetic`;
  - Entware's dropbear listens on 22 with password login;
  - there's no authorized key and no Entware `python3`.
- **KeeneticOS mocks:**
  - **`/bin/ndmc`:** a shell script that keeps a running config in `/tmp/ndm/running-config`.
    It starts with an `ip dhcp pool _WEBADMIN` block closed by `!`. It supports:
    - `show running-config`, which prints the file;
    - `ip dhcp pool <name> <verb> <value>`, which replaces or appends the line in that
      pool's block and rejects an unknown pool name;
    - `system configuration save`, which increments `/tmp/ndm/saves`.
    Anything else exits 1, so an unexpected command fails the test.
  - **The RCI stub:** a short Python HTTP server bound to loopback port 79. `GET
    /rci/ip/http` returns `{"port": 80, "ssl": {"enable": true, "port": 8443}}` as
    `application/json`, the state a router has after HTTPS is moved off 443. Any other
    path returns 404.
  - **Kernel modules:** shims for `lsmod` and `insmod`, ahead of any Entware applet on the
    init scripts' `PATH`.
    - `insmod` succeeds for `xt_comment`, `xt_TPROXY` and `xt_socket` placeholders.
    - `lsmod` lists those three once inserted.
    - The netfilter rules themselves are real iptables in the container.
- **`entrypoint.sh`:**
  1. creates the placeholder `.ko` files under `/lib/modules/$(uname -r)/`;
  2. creates the LAN bridge `br0` with an address from a documentation range;
  3. starts the RCI stub;
  4. runs `/opt/etc/init.d/rc.unslung start`, as KeeneticOS does at boot;
  5. stays in the foreground.

### Containers (`molecule/utils/playbooks/create.yml`, `destroy.yml`)

- **Network:** a dedicated Docker network with a fixed subnet; each host gets a static
  address.
- **Container:** `NET_ADMIN` and `NET_RAW` only, not privileged.
- **Readiness:** create waits until port 22 shows an `SSH-` banner.
- **Controller key:** create generates it as `~/.ssh/molecule_keenetic`, the name the
  scenarios list in `keenetic_user.authorized_ssh_keys`.
- **Destroy:** removes the containers and the network.

### Inventory (`molecule/inventory/hosts.yml`)

- **Group:** `keenetic`, with one host per scenario, limited by scenario name as in k3s.
- **Connection:** `ansible_user: root` and `ansible_port: 2222`, the port the role moves
  dropbear to. On the first converge the role finds 22 still open, connects there with the
  factory password, installs the key and the custom port, and switches to 2222. Idempotence
  connects to 2222 with the key.
- The address comes from the network above.

### Scenarios

Each scenario runs its own sequence: destroy, create, converge, idempotence, verify,
destroy.

| Scenario | Converge vars (test-sized) | Verify |
|---|---|---|
| `base` | role defaults for packages; `keenetic_user` with a test password and the molecule key; one extra repo with one package; one cron job | dropbear listens on 2222 and not 22; `authorized_keys` holds the molecule key; root's hash in `/etc/shadow` matches the test password; every default package shows in `opkg list-installed`; the repo file exists; the cron job is in root's crontab |
| `xray` | base vars plus `keenetic_xray_enabled: true` and `keenetic_xray_config_src` pointing at `molecule/xray/files/client.json`, a minimal profile (TPROXY inbound on the role's port, `freedom` outbound) | `xray version` reports `keenetic_xray_version`; `config.json` equals the profile; `geoip.dat` and `geosite.dat` exist; the hook and init script are executable; `S24xray status` says `xray running`; `iptables -t mangle -S XRAY_PRE` holds the TPROXY rule; `ip rule` has the fwmark rule; the `disabled` flag is absent |
| `pxe` | base vars plus `keenetic_pxe_enabled: true`, the default loaders, and one menu entry with a small kernel and initrd in `keenetic_pxe_images` | `S59tftpd status` and `S82pxehttpd status` report running; the loaders are in the TFTP root; the menu renders the entry; the images are under the HTTP root; `ndmc -c 'show running-config'` has `next-server`, `bootfile` and options 66 and 67 in the `_WEBADMIN` pool; `/tmp/ndm/saves` is at least 1 |

The xray and pxe scenarios also apply the base vars, because every real deploy runs
`connect` and `install` first.

### CI

- **Selection:** `.github/scripts/molecule-scenarios.sh`, the hardened script from the
  collections, adapted to the role layout.
  - A change under `tasks/`, `templates/`, `handlers/`, `defaults/`, `vars/` or `meta/`
    selects every scenario.
  - A change under `molecule/<scenario>/` selects that scenario.
  - A change to the harness (`molecule/utils`, `molecule/inventory`,
    `.config/molecule`, the script or the workflow) selects every scenario.
  - Docs-only changes select none.
- **Workflow:** `.github/workflows/ci.yml` keeps `lint`, adds the changes job and a
  molecule job on `ubuntu-24.04-arm`, the weekly schedule and `workflow_dispatch`.
- **Pins:** `molecule/requirements.txt` pins molecule 26.12.0 and ansible-core 2.22.1.
  `molecule/requirements.yml` pins `community.general` and `community.docker`.
- **Shared config:** `.config/molecule/config.yml` (molecule's base config for role
  repositories) sets the inventory, the playbooks and the test sequence.

## Interfaces

- No role variable, default or behaviour change is planned. A bug the scenarios expose is
  fixed only if it's small, and is recorded in `plan.md`.
- **New files:** `molecule/`, `.config/molecule/config.yml` and
  `.github/scripts/molecule-scenarios.sh`. `.ansible-lint` and `.yamllint` exclusions are
  updated if the harness needs them.
- **Security:** the test image ships the factory password `keenetic`. It's the documented
  default of a new Entware install and exists only in a throwaway container on a private
  Docker network. No real credential enters the repository.

## Behaviour

- A second converge that reports `changed` fails. Note the `touch` of the `disabled` flag
  is already `changed_when: false`.
- **Downloads:** converge downloads from public sources, as a real deploy does: Entware
  feeds, the xray release, geofiles, the iPXE loaders and the test images. A failed
  download fails the job; the scenarios add no retries the role doesn't have.
- **Unproven, settled by the first CI run:**
  - **The TPROXY rules on the runner's kernel.** The Ubuntu kernel builds TPROXY as a module.
    If it's not loaded, the rule fails; the workflow then loads it on the runner with
    `modprobe xt_TPROXY`, and that's recorded.
  - **The role's `ansible.builtin.user` password change on Entware's `shadow`** inside the
    container.

## Rollback

Revert the PR.

## Testing

- Local runs go through the controller container. The spike already covers Entware,
  dropbear and xray on arm64.
- yamllint, ansible-lint (production profile), shellcheck and actionlint pass locally.
- A dry run of the selection script covers push, a role change, a scenario-only change,
  docs only, an empty base and a bad base.

## Out of scope

- Real TPROXY interception of LAN traffic (no clients, and ndm never runs the hook).
- KeeneticOS itself: ndm, the web UI, components, reboots.
- The preflight failure paths (no aarch64, a missing module, HTTPS on 443).
- mips routers.
- `keenetic_xray_service_state: stopped` as its own scenario. Idempotence covers the
  state converge for `started`.
