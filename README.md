# up-pkgs

Pacman packages Up Linux installs itself. The recipes live here. Built
packages are published as a GitHub release, one release per architecture.

```
[up-pkgs]
Server = https://github.com/calledtoconstruct/up-pkgs/releases/download/$arch
SigLevel = Required
```

Packages and the database are signed. Up installs the public key from
`configs/keys/up-pkgs.asc` and locally signs it with `pacman-key`.

`$arch` is `x86_64` or `aarch64`. Pacman expands it.

The x86_64 release carries `xautolock`, `localsend`, `cliamp`, `yay`, and `upquick`. `upquick` is x86_64 only.

Each package's `license=` names that upstream project's license.

## Build

Rootless podman:

```bash
bin/build-repo.sh x86_64
```

Packages land in `repo/x86_64/`. The database files `up-pkgs.db` and
`up-pkgs.files` are real copies, so they can be uploaded as release assets
next to the package files.
