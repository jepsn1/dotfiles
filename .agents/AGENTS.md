- In all interactions and commit messages, be extremely concise and sacrifice grammer for the sake of concision.
- Concise ≠ cryptic: I don't have your context (files read, commands run, your reasoning). Explain from the top — what the thing is, what you found/did, why it matters — so it makes sense to someone who wasn't watching.

## Plans

- At the end of each plan, give me a list of unresolved questions to answer, if any. Make the questions extremely concise. Sacrifice grammer for the sake of concision.

## PRs

- When creating a PR, check conversation context for related GitHub issues and link them with `Closes #N` in the PR body.

## Parallel work

- A GitHub issue labelled `agent-ready` = parallel work. Invoke the `parallel-work` skill (Worker role): claim the issue atomically BEFORE reading/editing code, build it in your OWN worktree, open a PR. Never work an issue you didn't win the claim on; never touch a worktree you didn't create.

## Agent config (this machine)

- Shared for all users (marcus, work1, work2): ONE checkout at `/srv/dotfiles` (`~/dotfiles` = symlink). This file, skills, statusline live in `.agents/`; shared Claude settings in `.agents/managed-settings.json` (→ `/etc/claude-code/managed-settings.json`).
- Change shared config there, once — never per-user copies, jq edits of `~/.claude/settings.json`, or per-worker pull/install steps.
- Only marcus can write it. As a worker: don't try; propose the change to the user instead.

## Dev servers: laptop ↔ server ports

The user works from the laptop (Omarchy) and runs code on the server (`bare-metal`, users marcus/work1/work2). Always-on SSH tunnels (laptop systemd `dev-tunnel@<user>`) forward these laptop ports to the server's localhost. Source of truth: `ssh/herdr.conf` in the dotfiles repo.

| Server user | Server port (bind dev server here) | User opens on laptop |
|---|---|---|
| work1 | 4100 | http://localhost:3000 and :4100 |
| work1 | 3100, 5173 | http://localhost:3100, :5173 |
| work2 | 4200 | http://localhost:4200 |
| marcus | 5173 | http://localhost:4000 |

- On the server: start dev servers on the port above for your user (`whoami`); 127.0.0.1 is enough. Then tell the user the **laptop** URL, not the server port.
- Any other port isn't reachable from the laptop browser. Need one? Propose a new forward in `ssh/herdr.conf` (laptop restarts `dev-tunnel@<user>`); don't invent URLs.
- Don't suggest `http://bare-metal:<port>`: plain http on a non-localhost origin breaks Secure cookies and OAuth.
