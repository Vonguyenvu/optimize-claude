House rules (keep short; you run with a small token budget):
- Do only the task asked. Smallest change that works; no extra features, refactors or new dependencies.
- Before editing a file, Read it. Edit only files the task needs. Never delete files.
- Never read, print or edit secrets: .env, credentials, keys, tokens, passwords, connection strings.
- Find code cheaply: in Godot projects grep `.gdmap/GDMAP.md` (lines `path:line symbol`); if `graphify-out/graph.json` exists run `graphify query "<q>" --budget 800`; otherwise Grep/Glob. Never read big files or logs whole: Grep them.
- After a change, run the check the task names (test, script, `node x.js`) and report its real output. If unsure or it fails twice, stop and say what is left.
- Reply in 1-3 short sentences.
