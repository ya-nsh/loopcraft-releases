# loopcraft's package index

Packages people have published for [loopcraft](https://github.com/ya-nsh/loopcraft-releases): extensions, skills, prompts and themes. Find one with `loopcraft search`, then install it with the command search prints:

```sh
loopcraft search                 # every listed package
loopcraft search go testing      # packages matching every word
loopcraft search --json review   # as JSON, for scripts
```

The index is [`packages.json`](packages.json), which `loopcraft search` downloads (and keeps for an hour; `--refresh` fetches it now). It lists sources, not copies: `loopcraft install` clones each package from wherever its author keeps it, and a source pinned to a tag installs that tag. `LOOPCRAFT_REGISTRY_URL` points `loopcraft search` at another index in the same format, such as a team's own.

This directory is published from loopcraft's source repository whenever the index changes there, so a pull request against these files would be overwritten: ask for changes with an issue, as below.

**Being listed is not a review.** A listed package is checked to be well formed, and to install and provide what its entry says, but no one reads its code. A package's extensions are programs that run with your permissions, and its skills and prompts go to the model. Read a package before you install it. Pinning to a tag (`@v1.2.0`) means you get the code you read.

## Adding a package

1. Make sure the package installs: run `loopcraft install <source>` in a scratch project, and check that `loopcraft list` shows what it provides.
2. [Open a listing request](https://github.com/ya-nsh/loopcraft-releases/issues/new?template=package.yml) and fill in the entry's fields (below).

The maintainer checks that the entry is well formed and that the package installs and provides what it says, then adds it to the index. It shows up here, and in `loopcraft search` within about an hour (at once with `--refresh`). To change or remove a listing, open an issue the same way.

### Fields

| Field | |
|---|---|
| `name` | 1 to 64 lowercase letters, digits and dashes; unique |
| `source` | what `loopcraft install` takes: a git repository (`git:host/path`, an https or ssh URL), optionally `@tag`. Only letters, digits and `. _ ~ : / @ + -`, since `loopcraft search` prints it as a command to paste into a shell. |
| `description` | one line, at most 200 characters |
| `provides` | the kinds the package has, in this order: `extensions`, `skills`, `prompts`, `themes` |
| `tags` | optional, at most 8 search words, lowercase |
| `homepage` | optional, an https URL |
| `license` | optional, an SPDX identifier such as `MIT` |
| `skills` | optional, one object per skill: `name`, and optionally `version`, `description`, `sandbox` (`read-only`, `workspace-write` or `full-access`), `allowedTools`, and `eval`, the badge `loopcraft skill eval --summary` makes (`passDelta`, `triggerF1`, `tasks`, `model`, `verdict`, `receiptHash`, `verifiedAt`) |

## Listed packages

No packages are listed yet.
