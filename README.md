# bsdkit

bsdkit is a toolkit for installing, configuring and maintaining FreeBSD
servers. It covers the whole life of a machine: partitioning disks and
installing the base system, configuring it with Ansible, building cloud images
for AWS and DigitalOcean, and later upgrading the OS, packages and databases in
place.

> [!WARNING]
>
> **This is a personal toolkit, not a general-purpose product.**
>
> bsdkit encodes one administrator's opinions about how a FreeBSD server should
> look: package repositories, ZFS layout, dotfiles, SSH policy, service
> supervision and more. It is published because it is useful to its author, not
> because it has been made safe or convenient for anyone else.
>
> Many commands are destructive by design. The `install-*` commands wipe and
> repartition the disks you name. Others rewrite ZFS pools and filesystems, purge
> boot environments, delete snapshots, replace files under `/etc`, or upgrade
> the operating system of the machine they run on. Most of them do not ask for
> confirmation, and `bsdkit configure` will happily reshape a server that was
> set up some other way.
>
> Read the code before running anything, try it in a disposable VM first, and
> keep backups of any machine you point it at.

## Requirements

- FreeBSD (the default target is 15.x on amd64) for everything that runs on the
  server
- `zsh`, `git` and Ansible on the target machine; `bsdkit` checks for its
  dependencies and reports what is missing
- VirtualBox on the workstation, for the `bsdkit-vbox` image-building workflow

By default, releases and packages are fetched from a custom mirror
(`https://hub.olgeni.com/FreeBSD`). Set `BSDKIT_ROOT_URL`, `BSDKIT_TREE` and
`BSDKIT_PKGSET` to use a different source.

The package repositories on the mirror are signed (see pkgkit), and bsdkit
hosts check the signature: see [Package repository signature](#package-repository-signature).

## Installation

bsdkit runs from a git checkout:

```sh
pkg install zsh git
git clone https://gitlab.com/olgeni/bsdkit.git /usr/local/bsdkit
ln -s /usr/local/bsdkit/bsdkit /usr/local/sbin/bsdkit
```

`bsdkit update` later resets the checkout to `origin/master`, discarding any
local changes.

`test/test-user-data.sh` shows a complete bootstrap script suitable for cloud
user data.

## Usage

`bsdkit` is a single zsh script; each command is a function, invoked as:

```sh
bsdkit <command> [arguments]
```

Prefix a command with `with-quiet` or `with-verbose` to control how much
Ansible output is shown.

### Installing a system

These commands partition the given disks, install FreeBSD into
`BSDKIT_DESTDIR` (default `/mnt`) and run the Ansible playbook in a chroot.
They erase the target disks.

| Command                   | Layout                                  |
| ------------------------- | --------------------------------------- |
| `install-gpt-zfs`         | GPT, root on ZFS                        |
| `install-mbr-zfs`         | MBR, root on ZFS                        |
| `install-zfs`             | Root on ZFS using whole disks           |
| `install-gpt-ufs`         | GPT, UFS (single or multi partition)    |
| `install-mbr-ufs`         | MBR, UFS (single or multi partition)    |
| `install-mbr-ufs-gmirror` | MBR, UFS on a gmirror(8) mirrored array |

Partition sizes and labels, the pool name and the installed components are
controlled by `BSDKIT_*` environment variables, listed at the top of the
`bsdkit` script.

### Configuring a system

| Command                        | Description                                      |
| ------------------------------ | ------------------------------------------------ |
| `configure`                    | Apply the Ansible playbook to the local machine  |
| `configure-jail <jail>`        | Apply the playbook to a jail                     |
| `configure-crontab`            | Install the bsdkit crontab                       |
| `monit-setup`                  | Configure monit                                  |
| `install-dotfiles`             | Install the bsdkit dotfiles for the current user |
| `provision`                    | Run platform provisioning on AWS or DigitalOcean |
| `sysprep -t aws\|digitalocean` | Prepare the machine to be captured as an image   |
| `status`                       | Show the monit service summary                   |

Per-host settings live in `/usr/local/etc/bsdkit.yml` and are managed with
`config-get`, `config-set`, `config-del`, `config-keys` and `config-list`.

monit mails no alerts until `monit.alert` names a recipient. To send them
through a relay that accepts the host by its IP, such as the Google
Workspace SMTP relay:

```sh
bsdkit config-set monit.alert admin@example.com
bsdkit config-set monit.mail_from monit@example.com
bsdkit config-set monit.mailserver.host smtp-relay.gmail.com
bsdkit config-set monit.mailserver.port 465
bsdkit config-set monit.mailserver.ssl true
bsdkit monit-setup
```

`monit.alert_not_on` lists the events left out of the mail, as in monit's
`not on { ... }`, separated by commas: `config-set monit.alert_not_on
"instance, action"`. It defaults to `instance, action`, monit's own start,
stop and reload and the actions run by hand (`monit restart`, `monitor`,
`unmonitor`). `monit.mailserver.username` and `password` add SMTP authentication, and
`monit.mailserver.hostname` sets the name given in HELO/EHLO.

The playbook is split into roles under `playbook/roles` (SSH, pkg, ZFS,
PostgreSQL, MySQL, monit, runit services, Consul, Nomad, Vault, GitLab Runner
and others).

### Jails

`create-jail`, `make-thin-jail`, `make-full-jail`, `remove-jail`,
`start-jail` and `stop-jail` manage plain jails; `create-iocage` and
`create-iocage-jail` cover iocage.

### Maintenance and upgrades

These wrap the helpers in `libexec/`:

| Command                  | Description                                         |
| ------------------------ | --------------------------------------------------- |
| `upgrade-os`             | Upgrade the operating system                        |
| `upgrade-os-pkg`         | Upgrade a pkgbase system in a new boot environment  |
| `pkgbasify`              | Convert a tarball system to pkgbase                 |
| `upgrade-etc`            | Merge configuration changes into `/etc`             |
| `upgrade-loader`         | Update the boot loader                              |
| `delete-old-files`       | Remove files left over by an upgrade                |
| `upgrade-postgresql`     | Upgrade PostgreSQL to a new major version           |
| `upgrade-php`            | Switch to a new PHP version                         |
| `upgrade-python`         | Switch to a new Python version                      |
| `pkg-diff`               | Compare the packages installed on two servers       |
| `pkg-install`            | Pick packages to install with fzf                   |
| `pkg-delete`             | Pick orphaned packages to delete with fzf           |
| `pkg-leaves`             | Pick leaf packages to delete with fzf               |
| `rewrite-pool`           | Copy a ZFS pool onto a new device                   |
| `rewrite-filesystem`     | Rewrite a ZFS dataset and destroy the original      |
| `zfs-migrate-postgresql` | Move PostgreSQL data onto dedicated ZFS datasets    |
| `zfs-migrate-mysql`      | Move MySQL data onto dedicated ZFS datasets         |
| `update-runit`           | Update runit service definitions                    |
| `relocate-venv`          | Fix the paths in a Python virtualenv after a move   |
| `build`, `release`       | Build FreeBSD from source and produce release media |

`pkgbasify -C` checks a system that is already converted. It enables the
FreeBSD-base repository if it is off, verifies the packaged files and lists
the files in base directories that no package owns. With `-P` it moves them
into a report under `/var/db/bsdkit-pkgbasify`, asking for each one, or all of
them with `-y`. Files that still look in use stay in place: libraries that
packages or software in `/usr/local` link against, and kernel modules that are
loaded or named in `loader.conf` or `rc.conf`.

The source tree in `/usr/src` follows the system through the `FreeBSD-src`
and `FreeBSD-src-sys` packages (the `src` set). `pkgbasify` selects them when
`/usr/src` holds a tree that is not a git or svn checkout or a nullfs mount, and
`upgrade-os-pkg` adds them to a converted system whose `/usr/src` no package
owns, as does `pkgbasify -C -S` without upgrading anything. The packages are installed over the old tree and the files they do not
own are deleted, local changes included: real work belongs in a checkout. A
separate `/usr/src` filesystem, as on the stock ZFS layout, is not part of a
boot environment, so both commands share it with the new one, like `/var`,
after taking a snapshot of it.

There are also cleanup commands such as `purge-be`, `purge-ko`,
`purge-local-libdirs` and `destroy-zfs-snapshots`. As their names suggest, they
delete things.

### Package repository signature

The `bsdkit` package repository is signed with an RSA key held on the build
host (see pkgkit's README). The public half is committed here as
`keys/pkg-repo.pub`. bsdkit installs it on every host as
`/usr/local/etc/pkg/keys/bsdkit.pub` and writes the repository configuration
with signature checking turned on:

```
bsdkit: {
    url: "https://hub.olgeni.com/FreeBSD/packages-${ABI}-default-nox11",
    signature_type: "pubkey",
    pubkey: "/usr/local/etc/pkg/keys/bsdkit.pub"
}
```

`pkg` then rejects a catalogue that is unsigned or signed with another key,
and `pkg bootstrap` checks `Latest/pkg.pkg.pubkeysig` the same way. Where this
happens:

- `bsdkit configure`: the `bsdkit_pkg` role installs the key, writes
  `/usr/local/etc/pkg/repos/bsdkit.conf` and runs `pkg update -f` when either
  changes.
- The `install-*` commands: the key and configuration go into the new system.
- Jails get the host's repository configurations together with the keys they
  refer to.
- `test/test-user-data.sh` runs before bsdkit is cloned, so it carries a copy of
  the key inline. Keep it identical to `keys/pkg-repo.pub`.
- Not checked: the temporary `file://` repository used to install bsdkit's
  own runtime packages from a local package directory.

Signature checking is on only while `keys/pkg-repo.pub` exists. Without the
file the repository is configured unsigned, as before. A different
`BSDKIT_ROOT_URL` must serve repositories signed with the same key.

When the signature does not match, `pkg update` prints "Invalid signature,
removing repository" and the bsdkit packages disappear from the catalogue, but
**it still exits 0**, so a failed update can go unnoticed until an install
cannot find its package. Usual causes:

- the host has an old key after a key rotation: run `bsdkit update` and
  `bsdkit configure`;
- a set was published unsigned or signed with another key: fix it on the
  build host;
- the mirror still serves a cached catalogue (up to an hour after an upload):
  run `pkg update -f` again later.

### FreeBSD-base repository

`/etc/pkg/FreeBSD.conf` ships FreeBSD-base disabled.
`/usr/local/etc/pkg/repos/FreeBSD.conf` turns it on only where the base system
comes from packages: `bsdkit configure` writes `enabled: yes` when `/bin/sh`
belongs to a `FreeBSD-*` package and `enabled: no` otherwise, and keeps any
other key already in the block.

The url and keys come from `/etc/pkg/FreeBSD.conf`, which follows the system
across upgrades. `pkgbasify` and `upgrade-os-pkg` pin them in the overlay only
when they differ from the stock ones: a `-r` URL, `base_latest`, or the next
release while an upgrade is under way. `pkgbasify -C` reduces a block that only
repeats the stock values to `enabled: yes`.

## Building cloud images

`bsdkit-vbox` drives a local VirtualBox VM, and the `Makefile` chains its steps
into complete image builds:

```sh
make image-aws-zfs           # or image-aws-ufs
make image-digitalocean-zfs  # or image-digitalocean-ufs
```

Each target rebuilds the VM from a FreeBSD ISO, installs bsdkit over SSH with
`remote-exec`, reboots, and runs `sysprep`. The resulting disk can be uploaded
with `bin/upload-image-aws` or `bin/upload-image-do`.

`bin/upload-image-aws` takes long-term access keys from the environment, or an
AWS CLI profile such as an SSO one with `-p PROFILE` (log in first). The
profile path imports the image with `ImportSnapshot`, which needs the `vmimport`
service role in the account.

The VM is configured with `BSDKIT_VBOX_*` variables (`BSDKIT_VBOX_ISO`,
`BSDKIT_VBOX_EFI`, `BSDKIT_VBOX_DISK_SIZE` and so on). Other useful targets are
`start-vm`, `stop-vm`, `shell`, `logcat` and the snapshot targets.

The SSH key pairs in `keypairs/` are public, since they are part of this
repository. They exist so the build workflow can reach the VM; never authorize
them on a machine that is reachable from the network.

## Development

```sh
make lint   # ansible-lint
```

## License

BSD 2-Clause. See [LICENSE.md](LICENSE.md).
