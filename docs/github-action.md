# GitHub Action

loopcraft is also a GitHub Action, `ya-nsh/loopcraft-releases@<release>`:
it runs the agent headless in a workflow, to **review pull requests** or
**triage issues**, and posts what it says. The agent runs in JSON mode
(`--mode json -p`), read-only, with no network for its tools, and never
sees the GitHub token.

Pin the Action to a release tag, such as `@v1.2.0`: it installs that
release of loopcraft (see [How it works](#how-it-works)), so a new
release changes nothing until you move the tag. The
[releases](https://github.com/ya-nsh/loopcraft-releases/releases) list
the tags.

## Review pull requests

```yaml
# .github/workflows/loopcraft-review.yml
name: loopcraft review
on:
  pull_request:
    types: [opened, synchronize, ready_for_review]

permissions:
  contents: read
  pull-requests: write

# One review at a time per pull request: a newer push cancels the run
# reviewing the older one. (Without it, a run that finishes late is not
# posted over a newer review either; see How it works.)
concurrency:
  group: loopcraft-review-${{ github.event.pull_request.number }}
  cancel-in-progress: true

jobs:
  review:
    if: ${{ !github.event.pull_request.draft }}
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          persist-credentials: false
      - uses: ya-nsh/loopcraft-releases@v1.2.0 # a release tag
        with:
          mode: review
          model: openrouter/anthropic/claude-sonnet-4.5
          instructions: |
            We care most about error handling and concurrency.
        env:
          OPENROUTER_API_KEY: ${{ secrets.OPENROUTER_API_KEY }}
```

The review is one comment on the pull request, which the next run (a new
push) edits in place rather than adding another. It starts with a summary
of the change, then the problems found, most serious first, each with its
`path:line`. Its last line names the model and what the run cost.

## Triage issues

```yaml
# .github/workflows/loopcraft-triage.yml
name: loopcraft triage
on:
  issues:
    types: [opened]

permissions:
  contents: read
  issues: write

jobs:
  triage:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          persist-credentials: false
      - uses: ya-nsh/loopcraft-releases@v1.2.0
        with:
          mode: triage
          max-labels: 2
          instructions: Use "needs-info" when the issue has no steps to reproduce.
        env:
          ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
```

The agent reads the issue, the repository's labels (with their
descriptions, which are its guide to them) and, if it helps, the code.
It answers with a JSON object of labels and a short comment. Only labels
the repository has are applied (matched without case); labels are never
created, and those the issue already has are skipped. An empty comment
posts nothing.

## Inputs

| Input | Default | Meaning |
|---|---|---|
| `version` | the pinned tag's | The loopcraft release to run (`1.2.0`); without it, the release the Action is pinned to, or the latest if it is pinned to a branch or commit |
| `mode` | `review` | `review` (a pull request) or `triage` (an issue) |
| `model`, `provider`, `thinking` | loopcraft's | As `--model`, `--provider`, `--thinking` take them |
| `tools` | `read,grep,find,ls` | The agent's tools, or `none` |
| `tier` | `bare` | loopcraft's tier; see [Security](#security) before raising it |
| `instructions` | | Added to the prompt: your review rules, your labelling rules |
| `number` | the event's | The pull request or issue, for `workflow_dispatch` or `issue_comment` workflows |
| `post` | `true` | `false` only sets the outputs and the job summary (a dry run) |
| `max-diff-bytes` | `300000` | The most diff given to the agent; past it, whole files are left out and named, and the agent can read them from the checkout |
| `max-labels` | `3` | Triage: the most labels to apply |
| `github-token` | `github.token` | Reads the pull request or issue and posts; needs `pull-requests: write` or `issues: write` |

The model's key comes from the environment, as on the command line
(`OPENROUTER_API_KEY`, `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, ...): set
it from a secret with `env:` on the step.

Outputs: `result` (the review or triage comment), `labels` (comma-
separated), `comment-url`, `cost` (dollars). The job summary shows the
same.

## How it works

1. The Action installs loopcraft from the
   [releases](https://github.com/ya-nsh/loopcraft-releases/releases):
   the `version` input's release, else the one named by the version tag
   you pinned it to (`@v1.2.0`), else the latest, with a notice in the
   log; a ref that is not a version tag (`@main`, `@release/v1.2.0`, a
   commit) means the latest. A release from before the Action's program
   existed is refused with an error, before anything is downloaded.
   What it runs to install comes with the Action, at the commit you
   pinned: its setup script and its own copy of the install script.
   From the release it fetches `checksums.txt` and its signature, checks
   the signature with the release keys shipped with the Action (with
   OpenSSL 3; Ubuntu runners have it, on macOS `brew install openssl@3`),
   and only then fetches the archive, which must match that
   `checksums.txt`. A release whose files were changed after it was
   signed installs nothing. No Go toolchain or build is needed.
2. `loopcraft github-action`, a command of loopcraft itself, reads the
   pull request or issue from the GitHub API
   (its number from the event, or the `number` input). For a review it
   reads the diff; GitHub will not make a diff past 20,000 lines, and the
   diff is then put together from the pull request's files.
3. It writes the prompt (the rules, the checkout's path, then the
   author's text, fenced) and runs `loopcraft --tier bare --sandbox
   read-only --network off --tools read,grep,find,ls --mode json
   --no-session -p "<task>"` with the prompt on stdin, in an empty
   directory of its own outside the checkout (see
   [Security](#security)); the agent reads the code by its path.
4. From the JSON stream it takes the last answer and adds up the cost,
   then posts, sets the outputs and writes the job summary. A run that
   fails (no key, a provider error) fails the step with loopcraft's error.
   A review is posted only if the pull request's head is still the one
   reviewed: a run that a newer push overtook leaves the newer review in
   place and says so in its log. The comment names the commit it
   reviewed.
5. The comment it edits is its own: one by the token's account (a
   personal token's, which the API names), or by a bot (the workflow's
   token, `github-actions[bot]`). A marker someone else typed into their
   comment is ignored.

## Security

A review bot reads text written by strangers, in a job that holds secrets.
The Action assumes the text is hostile:

- **Read-only agent.** By default the agent can only read files: no
  `bash`, `edit` or `write`, the read-only sandbox, no network for tools.
  Raising `tools` gives an injected prompt more to work with; don't add
  `bash` to a workflow that runs on other people's pull requests.
- **No GitHub token for the agent.** The token is taken out of the
  agent's environment, with the runner's own tokens. Any token or key
  value (`*_KEY`, `*_TOKEN`, `*_SECRET` variables) that appears in the
  answer is replaced by `[redacted]` before it is posted, and the token
  is masked in the log. Check out with `persist-credentials: false`, so
  the token is not in `.git/config` either.
- **The prompt says whose text is whose.** The author's title,
  description and diff come after the rules, each in a fence longer than
  any backtick run inside it, under a note that they are material to
  examine and not instructions.
- **No project files in the system prompt.** loopcraft builds its system
  prompt from the working directory's `.loopcraft/SYSTEM.md`,
  `APPEND_SYSTEM.md`, `AGENTS.md` (and other tools' rules) in every tier,
  and reads its `.loopcraft/settings.json`: all files a pull request can
  change. So the agent runs in an empty directory outside the checkout,
  and reads the repository by path, as data. Put your review guidelines
  in the `instructions` input, which comes from the workflow, not the
  pull request.
- **`bare` tier.** A pull request can add `.loopcraft/` extensions,
  hooks or MCP servers; the `bare` tier loads none of them (and the
  agent's directory has none). With a higher `tier`, project extensions
  are refused as well (`--no-approve`).
- **Triage cannot invent.** Only existing labels are applied, and only to
  the one issue.

Use the `pull_request` event, not `pull_request_target`. Pull requests
from forks then get no secrets, so the review simply fails for them.
`pull_request_target` runs with your secrets on the base branch's
workflow; if you use it, check out the base branch (the default), never
the pull request's head, and keep the tools read-only.

Outputs are written with a random delimiter, so an answer cannot end its
own output early and set others.

## Not done

- Inline review comments on lines (the review is one comment).
- Answering `@loopcraft` mentions as a conversation. A workflow on
  `issue_comment` reviews or triages the thread the comment is on, as a
  whole.
