---
name: orca-box
description: Use when work involves the Orca server on the remote box: giving agents work, watching runs and terminals, installing a new agent, or logging one in. Every step goes through the `orca` CLI.
---

# Orca on the box

The box runs an Orca server inside a VM. This session reaches it with the `orca` CLI only. On the owner's computer the CLI already points at the box. A session running on the box itself (its home is `/home/<runtime user>`, for example one started through Remote Control) uses the local server: `orca status --json` shows `target.kind` as `local`, that is correct, and `ORCA_ENVIRONMENT` is not needed. Section 7 is for those sessions.

## 1. Confirm the target

```text
orca status --json
```

The output is long (hundreds of capability strings): read only `target.kind`, `runtime.reachable`, `runtime.connectionState` and `runtime.appVersion`, for example with `orca status --json | grep -E '"(kind|reachable|connectionState|appVersion)"'`. Expect `environment`, `true`, `connected` and the box's version. The server is headless, so `app.running` is `false` and `desktopWindowStatus` is `blocked`; that is normal. The target comes from `ORCA_ENVIRONMENT` (a name from `orca environment list`). If it is unset or the server is unreachable, tell the owner and wait.

`runtime.appVersion` is the server's version. The CLI on the owner's computer can be newer, and a command the server does not know fails with a clear error.

## 2. Learn the commands

```text
orca skills get orca-cli
```

That guide matches the installed CLI, so it is not copied here. For this box the useful parts are: `worktree create --agent` and `agent launch` to start work, `worktree ps` and `search` to see what runs, `terminal read`, `terminal send` and `terminal wait` to follow or steer an agent, `automations runs` for scheduled work. Paths and ids always refer to the box.

## 3. Install an agent

Run the agent's own install command in a terminal on the box, then read the output back. Find the install command in the agent's own documentation. It runs as the box's runtime user, not root, so it installs into that user's home.

A terminal needs a workspace. List them first with `orca repo list --json` and reuse a folder workspace if one fits. If none does, add one for a path that exists on any Linux box (`/tmp`, or the runtime user's home):

```text
orca repo add --path /tmp --kind folder --json
orca terminal create --worktree path:/tmp --title install --command "<install command>" --json
orca terminal read --terminal <handle> --json
```

`--title` is optional. The create reply may warn that the terminal is running but not discoverable; the terminal still runs and `terminal read` works. Close it when done with `orca terminal close --terminal <handle> --tab`. Reuse that workspace for the next install and tell the owner what was added; when it is no longer needed, see "Remove a project" below.

Check the result with a one-line prompt, for example `Reply with exactly: ok`.

A VM rebuild removes anything installed this way. Agents added after setup are reinstalled by the session that needs them.

## 4. Working with agents and projects

- Start a coordinator or worker with `orca agent launch`. Where Claude Code has not yet been accepted into Bypass Permissions mode, the Enter that `--prompt` sends lands on the confirmation, whose default is "No, exit", and Claude exits. Launch without `--prompt`, have the owner accept once, then send the brief with `orca terminal send --text "<brief>" --enter`.
- `orca terminal read` prints stacked fragments for full-screen agents and wrapped commands. Use `--screen` for what is rendered.
- A new terminal can take a few seconds to show output, and `terminal wait --for exit` timing out does not mean the command failed.
- `orca orchestration ...` works only inside an Orca terminal (outside it fails with `no_active_sender_terminal`). From outside, launch a coordinator agent with `agent launch`; the coordinator then uses `worker-start`. It needs the orchestration skill installed on the box (Settings > Orchestration in the Orca app); `orca skills install` installs only Orca's bundled skills.
- Environment variables an agent needs (for example Claude's `CLAUDE_CODE_OAUTH_TOKEN`) are set by the owner in the runtime user's `~/.profile`, which Orca's terminals read.
- Browser tabs: `orca tab create --url <url> --worktree path:<abs>` opens a page on the box, and `orca snapshot` reads its DOM. `orca screenshot` captures that tab when the capability list in `orca status --json` contains `browser.screencast.v1`; without it the image can be a flat single colour, so look at the PNG before relying on it. It was tested only while the owner's Orca desktop app was open. To check how a page looks at set widths, use `agent-browser` (on the runtime user's PATH, with its own Chrome): start the app on a free port, then `agent-browser --args "--no-sandbox" open http://localhost:<port>`, `agent-browser set viewport <w> <h>`, `agent-browser screenshot <path>`, `agent-browser close`, and read the PNG. Chrome cannot start with its sandbox on this box (Ubuntu 24.04 blocks it), so pass `--no-sandbox` only on that first `open`, and only for pages the project itself serves on localhost. Images with `loading="lazy"` came out blank in a full-page screenshot of a page that was not scrolled first; a blank image there is not proof the page is broken. Run `agent-browser skills get core --full` for the other commands.

### Giving work

Pick by what you expect back. From outside an Orca terminal, `--repo id:<repoId>` is needed (the id is in `orca repo list --json`).

- Handoff, nothing comes back: `orca worktree create --repo id:<repoId> --name <n> --no-parent --agent claude --prompt "<brief>" --json`. It is handed off once the reply gives the worktree id, the agent handle and `prompt.outcome` of `handed-to-terminal` or `journaled`. Never resend on silence; retry a lost reply with `--retry-launch <operationId>`. For an existing worktree use `orca agent launch --agent claude --worktree id:<repo>::<path> --prompt "<brief>"`. Terminal handles go stale after an Orca restart, so list them again.
- Team: hand off a claude coordinator whose brief tells it to use the orchestration skill: create a Run and Tasks, start workers with `worker-start`, end its turn and let Orca wake it. Keep the coordinator on the box: the Run stays on the coordinator's runtime. The owner's split, which the coordinator's brief states: claude coordinates and does not write the code; codex (`--agent codex`) and GLM through opencode (`--agent opencode`) write the code and run the tests. What a team run (claude coordinator; codex, opencode and grok workers) ran into:
  - `worker-start --worktree new-child` alone creates the worktree from the repo's initial commit, not from the coordinator's branch, so a QA worker found nothing to test. Add `--base-branch <coordinator branch>` (tested on server 1.4.247) for any worker that builds on earlier work. The worktree's directory name and its branch (taken from the Task title) differ, so a worker reads its branch with `git branch --show-current`, not from the path.
  - A dispatch reported `input_accepted` while opencode sat at an empty prompt for about 7 minutes. After `worker-start`, read the worker's terminal with `--screen` to see that it began; if not, resend the brief with `orca orchestration send`.
  - grok asks "Do you trust the contents of this directory?" the first time it runs in a repo, and `worker-start` fails at `agent_readiness` (`agent-trust-workspace`). Answer `y` in that terminal once (grok saves it in `~/.grok/trusted_folders.toml`), release the dead terminal and retry with `--retry-of <dispatch_id>`.
  - An Orca restart during `worker-start` left a dispatch in `start_unknown`, and `orchestration send` never reached a worker that had not had its first turn. What worked: `worker-abandon` the dispatch, set the Task back to ready, and start it again on the same idle terminal with `--terminal <handle>`.
  - opencode's free model endpoint went away mid-task (`Upstream request failed: Endpoint is unavailable`), and opencode once ended a turn without `worker_done`. Check an opencode worker's screen when it goes quiet instead of waiting for its signal.
  - `worker-start --agent opencode` works on server 1.4.287, with or without `--model <provider/model>`. Without it, Orca uses opencode's default model from the Orca app's settings; when that default is a model opencode cannot reach, the worker fails at `dispatch_input` with `model not found`. List the models opencode can use with `opencode models` in a terminal on the box. Agent id `opencode2` has no command on the box; use `opencode`.
  - Worktrees do not have the main checkout's gitignored files (`.env`, local media, `docs/plans/`). A brief points the worker at those files by absolute path in the main checkout.
- Android QA: a QA worker is a claude worker. Its brief names the `mobile-qa` skill, the persona and the device (`qa1` or `qa2`), and the worker builds the app before it boots an emulator.
- Scheduled: `orca automations create --name <n> --trigger "<cron>" --timezone UTC --prompt "<brief>" --provider claude --repo id:<repoId> [--precheck "<cmd>"] --json`; test with `automations run <id>`, read history with `automations runs --id <id>`, stop with `automations edit <id> --disabled`. A failing precheck gives status `skipped_precheck` with no worktree and no agent; `automations run` bypasses the precheck, scheduled runs honour it. The server owns the scheduler: a scheduled run was seen to complete while the owner's desktop app was quit (observed, not guaranteed).

A worker brief names the tools (`agent-browser` and its commands, not "the browser tool"), gives the exact first-open command with `--args "--no-sandbox"` (a worker does not read this skill, and Chrome does not start without it), lists the widths to check (for example 360, 390, 768, 900, 1024, 1280, 1440), says not to ask questions but to write `blocked.md` and stop, says not to push (use local git), says to stop any server it started, and ends with the completion signal: `orca worktree set --worktree active --comment "done: <one line>" --workspace-status in-review`. Wait by polling `orca worktree show --worktree id:<id>` for that status; `terminal wait --for tui-idle` only says the agent's screen is idle; a coordinator waiting for its workers is idle too, so it is not proof of completion.

Do not accept "done". Read the git log and the files, and look at the PNGs the agent says it took. Look for servers and browsers left running (`ss -ltnp` and `pgrep -a chrome` in a terminal on the box) and stop them: a worker once left `python3 -m http.server` running against its brief, and opencode twice left agent-browser's Chrome running. Fonts differ between the box and the owner's computer, so offer the owner the page to look at: serve it with `systemd-run --user --unit=<name> --working-directory=<worktree> python3 -m http.server <port> --bind 127.0.0.1`, open it with `orca tab create --url http://localhost:<port> --worktree id:<repo>::<path> --json`, and `systemctl --user stop <name>` afterwards.

To bring text or an image back, `orca terminal read` can return only the echoed command for long or slow output, and repeated commands sent into one long-lived terminal read back stale or partial. Use a fresh terminal per chunk: `orca terminal create --worktree <selector> --command "base64 -w 200 <file> | sed -n '<a>,<b>p'" --json` with 700 lines per chunk, `orca terminal wait --terminal <handle> --for exit`, then `terminal read`, decode the joined chunks locally and close each terminal. This brought back 2.2 MB intact.

Every test leaves state on the box: worktrees and their terminals, a viewing unit, automations, projects. List what you created and ask the owner before removing it, then use `orca worktree rm --worktree id:<id>`, `orca terminal close --worktree <selector> --all`, `systemctl --user stop <name>`, `orca automations edit <id> --disabled` (`remove` also deletes the run history) and the steps below.

### Remove a project

`--setup` takes the project's `repoId`, the `id` that `orca repo list --json` shows (`orca project setups --json` lists the same projects with `repoId` and `path`). `orca project setup-delete --setup <repoId>` removes the project record and refuses while it has open terminals or saved workspace details; `--force` overrides that. Do it in this order:

1. `orca terminal list --json` and look for terminals whose `worktreePath` is the project's path. The owner may have opened some from the mobile app; ask before closing them, since closing ends that agent session. Close with `orca terminal close --terminal <handle> --tab`.
2. Run `setup-delete` without `--force`. With the terminals closed it can still refuse because of saved workspace details, which belong to a project you are removing anyway, so then repeat with `--force`.
3. Check with `orca repo list --json` and `orca terminal list --json`.

The command deletes no files. To remove the directory too, run `rm -rf <path>` in an Orca terminal on the box, never for a shared path such as `/tmp`. `orca worktree rm` removes a non-root git worktree with its directory; for a project's root it fails with "Cannot delete the project root workspace".

## 5. Steps that belong to the owner

- Logging an agent in (device codes, browser sign-in). Start the login command in a terminal, show the owner the prompt it prints, and wait. Never write a code, token or URL into a chat, log or commit.
- Pairing a device with the box.
- The first-run "Bypass Permissions" confirmation of Claude Code in an automation. A run stays `dispatched` until the owner accepts it in that run's terminal.

## 6. Not done from here

Updating Orca on the box, rebuilding the VM and changing the host belong to the session that keeps the box scripts. Tools a project needs (ffmpeg, a browser build, fonts) are installed by a script in that project's repo, without sudo, not by the box scripts. Android QA tools are the exception: shared by all projects, they are installed by the `mobile-qa` skill on first use.

## 7. Working on the box itself

- Remote Control: the owner reaches Claude Code sessions on the box from the Claude desktop, mobile and web apps through `claude remote-control`, run in an Orca terminal in a folder workspace in the runtime user's home. It needs a full claude.ai login on the box: `CLAUDE_CODE_OAUTH_TOKEN` can only make model requests and cannot start Remote Control, so start it as `cd <workspace> && env -u CLAUDE_CODE_OAUTH_TOKEN claude remote-control --name <name>`. Within about four hours of it stopping, `--continue` restores its session. After about 10 minutes without network it exits. It is not restarted automatically (owner's decision): the owner restarts it from the Orca app. Do not move it into a systemd service: its sessions inherit the Orca terminal's environment (`ORCA_TERMINAL_HANDLE` and the rest), which is why `orca orchestration` commands work from them (`run-list` was tested, write commands were not).
- The VM reaches no device on the owner's LAN unless the owner has listed its address and TCP port on the host; the host itself stays unreachable. If a project needs one, ask the owner to list it; never try to get around the firewall.
- node comes from nvm, which is loaded only in interactive shells: `bash -lc '<cmd>'` does not find `node` or `npx`, `bash -lic '<cmd>'` does.
- The box's `gh` may hold a fine-grained token, which cannot read `statusCheckRollup` ("Resource not accessible by personal access token", even with Commit statuses and Actions read). To wait for a PR's checks, poll `gh run list --branch <branch> --json headSha,status,conclusion` instead.
- `gh pr edit` fails on the box's `gh` (2.45.0, from Ubuntu) with a GitHub "Projects (classic)" deprecation error. Update a PR's title or body through the REST API instead: `gh api -X PATCH repos/<owner>/<repo>/pulls/<n> -f body=@<file>` (or `-f title=...`).
- Git's identity on the box is the `gh` account's noreply address, set by the box scripts. Do not pass an identity on each commit; if `git config user.email` is empty, tell the owner.
- `gh auth login --with-token` shows a pasted token on screen. When the owner logs `gh` in, have them run `read -rsp 'Paste token: ' T; printf '%s' "$T" | gh auth login --with-token; unset T`.
