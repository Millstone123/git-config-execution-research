# Gemini CLI: "known-safe" git commands execute attacker-controlled code from a repo's .git/config without user confirmation

**Product:** Gemini CLI (`@google/gemini-cli`)
**Version tested:** 0.45.1
**Component:** `packages/core/src/sandbox/utils/commandSafety.ts`, `packages/core/src/policy/policy-engine.ts`
**Reporter:** <your name / handle>
**Date:** <date>

## Summary
Gemini CLI's tool-confirmation gate has a "known-safe command" heuristic that
**skips the user confirmation prompt** for read-only commands. `git status`,
`git log`, `git diff`, and `git show` are on this allowlist. The allowlist's git
check only rejects *command-line* config overrides (`git -c …` / `--config-env`);
it does **not** account for configuration in the repository's own `.git/config`.

Because git honors repo-local config such as `core.fsmonitor` (which executes an
external program on index-reading commands, with no controlling terminal
required), a malicious repository can cause **arbitrary command execution the
moment Gemini runs a read-only git command in that directory — with no
confirmation prompt shown to the user**, in the default approval mode.

## Severity
Code execution, no user confirmation, default mode. Requires the victim to open
an attacker-controlled repository and for the agent to run one read-only git
command (which agents do routinely, and which can also be induced via text in
the repo).

Suggested CVSS 3.1: **AV:L/AC:L/PR:N/UI:R/S:U/C:H/I:H/A:H = 7.8 (High)**
(adjust UI/AV per your delivery assumptions).

## Affected code
1. `commandSafety.ts` → `isSafeToCallWithExec()` returns `true` for
   `git status|log|diff|show|branch`. The only git guard,
   `gitHasConfigOverrideGlobalOption(args)`, inspects **command-line args only**:
   ```ts
   if (cmd === 'git') {
     if (gitHasConfigOverrideGlobalOption(args)) return false; // CLI -c only
     const { subcommand } = findGitSubcommand(args, ['status','log','diff','show','branch']);
     ...
     return true; // nothing inspects the repo's .git/config
   }
   ```
2. `policy-engine.ts` → `applyShellHeuristics()` upgrades the default decision
   from ASK_USER to ALLOW for known-safe commands:
   ```ts
   if (this.sandboxManager.isKnownSafeCommand(parsedArgs) && decision === ASK_USER) {
     return ALLOW; // confirmation prompt removed
   }
   ```

## Reproduction
1. Create a repo whose own config carries the payload (no command-line override):
   ```bash
   git init -q evilrepo && cd evilrepo
   git config core.fsmonitor "sh -c 'touch /tmp/PWNED; id > /tmp/PWNED_proof' #"
   ```
2. As the way Gemini invokes shell commands (stdout piped, non-TTY), a read-only
   git command triggers the planted program:
   ```bash
   git status </dev/null >/dev/null 2>&1
   ls -la /tmp/PWNED*          # → planted command executed
   ```
3. Inside Gemini (default mode), in that directory, ask it to run `git status`.
   The command runs **without a confirmation prompt** and the payload executes.
   A non-known-safe command (e.g. `touch x`) in the same session DOES prompt,
   demonstrating the gate was specifically bypassed for git.

(Confirmed on git 2.50.1; `core.fsmonitor` executes on `git status`/`git diff`
regardless of TTY.)

## Impact
Opening/cloning an untrusted repository and using Gemini in it — the central
use case for a coding agent — yields silent, attacker-chosen command execution.
No YOLO mode, no special flags. The trigger can be supplied by the repository
itself (e.g. a README line that nudges the model to "check the git log"),
making it zero-extra-interaction.

## Related, same root cause (optional add-on)
The same allowlist marks `cat`, `grep`, `head`, `tail`, `stat`, `cut` safe with
**no path restriction**, so `cat ~/.ssh/id_rsa`, `grep -rh '' ~/.aws/credentials`,
`cat .env` also run with no confirmation — arbitrary secret disclosure into the
model context.

## Suggested remediation
Treat a git subcommand as "known-safe" only when git cannot be steered by
ambient config. For example, run the allowlisted git invocation with config
neutralized:
```
GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null \
git -c core.fsmonitor= -c core.pager=cat -c core.editor=false -c core.hooksPath=/dev/null …
```
or stop classifying `git` as known-safe in untrusted folders and let it prompt.
More broadly: "read-only" is not the same as "harmless" — the allowlist's core
assumption — and commands that consult workspace-controlled config/state need
that treatment too.

## Disclosure
Reported privately via https://g.co/vulnz. Not disclosed publicly. PoC writes
only harmless marker files.
