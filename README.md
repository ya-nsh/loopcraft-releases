# loopcraft releases

Signed release binaries of **loopcraft**, an agent harness for coding in
one static binary. Website and docs: https://loopcraft.devaa.dev

This repository holds only releases. loopcraft's source is private.

## Install

```sh
brew install ya-nsh/tap/loopcraft
```

or, on macOS and Linux:

```sh
curl -fsSL https://github.com/ya-nsh/loopcraft-releases/releases/latest/download/install.sh | sh
```

or download the archive for your platform from
[Releases](https://github.com/ya-nsh/loopcraft-releases/releases) and check
it against `checksums.txt`. `loopcraft update` installs new versions and
refuses any release whose signature does not match a key built into the
binary.

## Licence

loopcraft is free to use, including at work, under the
[loopcraft Software License](LICENSE). The open-source components it
includes are listed in `THIRD_PARTY_NOTICES.txt` in every archive.
