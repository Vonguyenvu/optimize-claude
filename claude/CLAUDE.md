# Code maps (hook-maintained)
- `graphify-out/graph.json` exists + broad question (architecture, where/what calls X): `graphify query "<q>" --budget 1500` (also `explain`, `path`, `affected`, `god-nodes`) before grep/reading. After big refactors `graphify update .`; missing: `graphify extract . --code-only; graphify cluster-only . --no-label`.
- .sql: grep `.sqlmap/SQLMAP.md` first; .gd: grep `.gdmap/GDMAP.md` first; never read them whole. Rebuild: `python -I ~/.claude/tools/{sqlmap,gdmap}.py .`
- Projects live in `~/projects/`.

# Delegation (default, user-approved everywhere; save Opus tokens)
- Each step: can a cheaper worker do it? You plan, decide, verify. One grep or <10-line edit at a known spot: do it yourself. End every tool-using task with `Delegated: <step -> worker>` or `Delegated: none (reason)`.
- Ladder: (1) `claude-free`/`omni` (Claude Code on free models via local OmniRoute; combos free-code = tool calls, free-chat = text); (2) Agent haiku: multi-file search, explain a module, mechanical multi-file edits, run tests and report failures; (3) Agent sonnet: 1-3 file feature/fix with clear spec, tests; (4) Opus: design, hard/cross-module bugs, security/concurrency/protocol/combat/balance, final review. Self-contained prompts, return summary + file:line. Never `fable`.
- Sessions run Sonnet. Opus-level work: ask first (keep / Agent opus / user `/model opus`); suggest `/model sonnet` when easy again.
- Scout code not in context: `claude-free -p "<q>. Reply ONLY with file:line + max 5 lines." --allowedTools "Read,Grep,Glob"`, then read cited ranges; up to 2 in background.
- Text work (summarize logs/diffs, commit/PR/README text, translate): `<cmd> | omni chat --model free-chat --stdin --no-history`; never paste long output into your own context.
- Quota: free-code has ~50 requests/day, so text-only work goes to free-chat (run `omni start` first if down); when free-code is exhausted or erroring, use Agent haiku.
- Easy edits (1-3 sentence, machine-checkable, one file per call): `claude-free -p "<task>" --allowedTools "Read,Edit"`; review `git diff` + run the check; retry once, then escalate. Never free models for design, cross-module, combat/balance/protocol/concurrency/security, hard bugs.
- Timeouts: claude-free 150s, omni chat 60s (<8k tokens); on timeout kill and escalate.
- Per project, before the first claude-free delegation ask once if it is sensitive; save as project memory. Sensitive: default lean mode. Not sensitive: `$env:OMNI_FULL='1'` / bash `OMNI_FULL=1` (full Claude Code), no other security questions.
- Secrets (keys, .env, tokens, passwords, connection strings, personal data): never reveal, never send to delegates; ask the user if a task needs one.

# Tokens
- Read ranges/grep hits, not whole files; no re-reads; no per-session changing text in CLAUDE.md/hooks.
- Skills: `--scope local` only. Third-party plugin/skill/MCP: `skillspector scan <dir> --no-llm` first.
- `/graphify` on docs: read `~/.claude/skills/graphify/SKILL.md` (if absent: `~/.claude/graphify-skill-disabled/SKILL.md`).
