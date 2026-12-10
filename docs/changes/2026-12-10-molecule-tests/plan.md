# Plan: molecule tests for the keenetic role

Tier: feature. Spec: `spec.md` in this folder.

## Tasks

1. **Test image.**
   - Files: `molecule/utils/image/{Dockerfile,entrypoint.sh,ndmc,rci.py,lsmod,insmod}`.
   - Test: build the image for arm64, start it with `NET_ADMIN` and `NET_RAW`, then check:
     - SSH on 22 accepts root with the factory password;
     - `ndmc -c 'show running-config'` prints the `_WEBADMIN` pool, and a pool write
       shows up;
     - the RCI stub returns its JSON on loopback port 79, as `application/json`;
     - `insmod` of the placeholder makes `lsmod` list `xt_TPROXY`;
     - `br0` has its address.
   - Done when: every check passes, and the image has no Entware `python3`.
2. **Harness.**
   - Files:
     - `.config/molecule/config.yml`;
     - `molecule/requirements.{txt,yml}`;
     - `molecule/inventory/hosts.yml`;
     - `molecule/utils/playbooks/{create,destroy}.yml`;
     - `molecule/utils/controller/{Dockerfile,run.sh}`, from the server pilot.
   - Test: `molecule create` then `molecule destroy` for one scenario through the controller.
   - Done when: the container comes up with an SSH banner, then the container and network
     are gone.
3. **base scenario:** `molecule/base/{molecule.yml,converge.yml,verify.yml,vars/main.yml}`.
   - Test: `molecule test -s base` through the controller.
   - Done when: converge, idempotence and verify pass.
4. **xray scenario:** `molecule/xray/`, with `files/client.json`.
   - Test: `molecule test -s xray`.
   - Done when: it passes.
5. **pxe scenario:** `molecule/pxe/`.
   - Test: `molecule test -s pxe`.
   - Done when: it passes.
6. **CI.**
   - Files: `.github/scripts/molecule-scenarios.sh` (role layout, per the spec's selection
     rules) and `.github/workflows/ci.yml` (changes job, molecule job on
     `ubuntu-24.04-arm`, schedule, `workflow_dispatch`).
   - Test: shellcheck; actionlint; a dry run of the script for push, a role change, a
     scenario-only change, a harness change, docs only, an empty base and a bad base.
   - Done when: each case selects as in the spec.
7. **Docs.**
   - README: a Testing section with what's mocked and what isn't covered.
   - CHANGELOG: a `2026-12-10` section.
   - Lint configs: exclusions, if the harness needs them.
   - Test: yamllint and ansible-lint over the repository.
   - Done when: both pass, and the README matches the scenarios.
8. **CI iterations:** with your approval, push and open the PR. Fix what the first runs
   expose, one push at a time, and record each fix in Deviations.
   - Done when: lint and the 3 molecule jobs pass.
9. **After CI is green:** the README records the simulated platform under its tested
   platforms. Then squash into one signed commit.

## Verification

- `yamllint -c .config/yamllint.yml .`
- `ansible-lint -c .config/ansible-lint.yml`
- `shellcheck .github/scripts/molecule-scenarios.sh molecule/utils/image/{entrypoint.sh,ndmc,lsmod,insmod} molecule/utils/controller/run.sh`
- `actionlint .github/workflows/ci.yml`
- `molecule test -s base`, `-s xray` and `-s pxe` through the controller container.
- The selection script dry run above.
- CI on the PR: lint, changes and the 3 molecule jobs.

## Deviations

- 2026-12-10, task 1: the image installs Debian's `python3`, not `python3-minimal`,
  whose stdlib lacks `http`; the RCI stub needs it. Ansible still uses
  `/opt/bin/python3`, set in the inventory as the README requires.
- 2026-12-10, task 1: `/opt/etc/{passwd,group,shells,shadow,gshadow}` are real files,
  not the generic installer's symlinks to `/etc`. That's how KeeneticOS has them, and
  Entware's `usermod` refused the symlink. The factory hash is SHA-512: Entware's glibc
  2.27 can't verify Debian's default yescrypt, so dropbear refused the factory password.
- 2026-12-10, task 2: create and destroy run with the controller's Python. The group's
  `ansible_python_interpreter` is the router's `/opt/bin/python3`.
- 2026-12-10, task 3: verify checks root's password by logging in over SSH with public
  keys disabled. Without passlib, ansible-core's built-in SHA-512 derives its own salt,
  so recomputing the hash in verify can't match it.
- 2026-12-10, task 3: verify loads the role defaults with `include_vars` under
  `verify_defaults`. As `vars_files` they outranked the inventory's `keenetic_user`.
- 2026-12-10, task 3: `.config/ansible-lint.yml` gains `mock_roles: [keenetic]`.
  ansible-lint doesn't read molecule's `roles_path`.
- 2026-12-10, task 4: the image preinstalls Entware `busybox` and points its
  `/opt/sbin/lsmod` and `insmod` applets at the shims. The role's busybox put them
  first on the init scripts' `PATH`, and `xray start` timed out waiting for
  `xt_TPROXY`.
- 2026-12-10, task 4: the controller image adds `unzip`. The role extracts the xray
  release on the controller.
- 2026-12-10, task 6: the workflow loads `xt_TPROXY`, `xt_socket` and `xt_comment` on
  the runner up front, rather than only after a failure as the spec allowed.
  This stands in for the firmware component a real router needs installed.
- 2026-12-10, task 2: destroy keeps the Docker network (the spec said it removes it),
  because a local controller container stays attached to it, as in the server pilot.
- 2026-12-10, review: each converge gains a second play without `ignore_unreachable`
  that pings and asserts `ansible_port` is 2222. Otherwise a broken re-run connection
  would pass idempotence with nothing executed. xray verify also checks the
  `PREROUTING` jump into `XRAY_PRE` and the `local default` route in the xray table.
  The lint job installs `molecule/requirements.yml` for `community.docker`. The image
  drops Debian's unused `iptables`.
- 2026-12-10, review, declined: a TFTP fetch in pxe verify (Entware `curl`'s TFTP
  support is unverified; the daemon's status and staged files are checked), and a
  checksum pin for the Entware bootstrap (it mirrors a real router's install; the weekly
  run catches feed drift).
- 2026-12-10, review follow-up: the strict converge play exposed a role bug.
  `tasks/connect.yml` probed the custom SSH port before dropbear was reconfigured and
  restarted, so on first contact `ansible_port` stayed 22. The probe now follows the
  restart (CHANGELOG, Fixed). This is the one role change in this PR; it's small, as
  the spec allows.
