# optimize-claude (Claude Code setup, Windows + Ubuntu)

Máy mới — Windows:
```powershell
git clone https://github.com/Vonguyenvu/optimize-claude $HOME\dotfiles
powershell -ExecutionPolicy Bypass -File $HOME\dotfiles\bootstrap.ps1
```
Máy mới — Ubuntu (repo nằm chỗ khác thì script tự tạo link `~/dotfiles`):
```bash
git clone https://github.com/Vonguyenvu/optimize-claude ~/dotfiles
bash ~/dotfiles/bootstrap.sh
```
Cập nhật máy đã cài: `git -C ~/dotfiles pull` (hooks/tools/CLAUDE.md có hiệu lực ngay).
Chạy lại `bootstrap.ps1 -SkipInstall` / `bootstrap.sh --skip-install` khi `settings.base.json` hoặc danh sách plugin thay đổi.

Mỗi script Windows có bản Linux đi kèm, sửa một bên thì sửa cả bên kia:

| Windows | Linux |
|---|---|
| `bootstrap.ps1` | `bootstrap.sh` (apt, symlink thay junction, PATH qua `~/.bashrc`) |
| `claude/hooks/graphify-auto.ps1` | `claude/hooks/graphify-auto.sh` (bootstrap.sh tự đổi lệnh hook trong settings) |
| `omniroute/omni.ps1` | `omniroute/omni.sh` |
| `bin/omni.cmd`, `bin/claude-free.cmd` | `bin/omni`, `bin/claude-free` |

| Thành phần | Cách đồng bộ |
|---|---|
| `claude/CLAUDE.md` | `~/.claude/CLAUDE.md` import `@~/dotfiles/claude/CLAUDE.md` |
| `claude/hooks`, `claude/tools` | junction (Windows) / symlink (Linux) `~/.claude/hooks`, `~/.claude/tools` |
| `claude/settings.base.json` | merge vào `~/.claude/settings.json` (giữ key khác) |
| `wezterm/wezterm.lua` | junction/symlink `~/.config/wezterm` (tự nhận Windows/Linux) |

## OmniRoute (model miễn phí: việc phụ ở mọi dự án, không gửi secret)
`claude` = Claude thật (làm chính). `claude-free` = Claude Code qua OmniRoute (model miễn phí), profile riêng `~/.claude-free`; Claude chính tự giao việc phụ cho nó theo CLAUDE.md.

`bootstrap.ps1` (hoặc `omni setup-free`) tự làm sẵn, không cần key:
- Provider miễn phí không cần key: DuckDuckGo AI Chat (`ddgw`), Cloudflare AI Playground (`cfp`, cần Chromium — tự tải).
- Combo `free-code` (mặc định của `claude-free`): OpenRouter Nemotron-3 Ultra 550B (`omni key openrouter`, nhận yêu cầu 12k+ token, ~50 lượt/ngày miễn phí) → Groq gpt-oss-120b / qwen3.8-27b / gpt-oss-20b (`omni key groq`) → DuckDuckGo. Chỉ gồm model gọi tool được. Lệnh phụ (đặt tiêu đề...) chạy bằng Groq để giữ lượt OpenRouter. FreeLLMAPI đã thử: nguồn không key quá ít lượt, không cần.
- `claude-free` chạy prompt gọn: bỏ plugin/hook/MCP/slash command (`--setting-sources project,local --strict-mcp-config --disable-slash-commands`), tool Read/Edit/Write/Bash/Glob/Grep, quy tắc ngắn `claude/free-rules.md` qua `~/.claude-free/CLAUDE.md`. KHÔNG dùng `--bare`: nó bật CLAUDE_CODE_SIMPLE=1, chỉ còn Bash/Edit/Read (mất Write/Glob/Grep). Prompt vẫn > 8k token/phút của Groq nên Groq chỉ là dự phòng cuối. Cần đầy đủ: `$env:OMNI_FULL=1` (bash: `OMNI_FULL=1 claude-free ...`). Nén Caveman/RTK đã thử: không giảm token, làm hỏng việc → tắt. Gặp 413/429/503 thì đợi 1 phút.
- Our Free Model (do user yêu cầu, 2026-11-30): plugin dsh chạy chế độ độc lập ở `~/our-free-model`, cổng 127.0.0.1:18900, nối vào OmniRoute với tiền tố `ofm/`; đứng đầu `free-code` (DeepSeek V4.1 Flash, Big Pickle). `omni start` tự bật nó. Lưu ý: nhánh miễn phí giả làm ứng dụng OpenCode, có thể bị chặn bất cứ lúc nào; KHÔNG đăng nhập các "kênh tài khoản". Cài trên máy mới: `git clone --depth 1 https://github.com/Ebony-Vinyl/dsh-our-free-model ~/our-free-model`, `npm ci --ignore-scripts` trong đó, `npm i -g bun`, chạy `omni start`, rồi tạo node OpenAI-compatible (tiền tố `ofm`, base URL `http://127.0.0.1:18900/v1`) trên dashboard và dán `forwardKey` trong `~/.our-free-model/settings.json`.
- Gemini: tài khoản không đủ điều kiện gói miễn phí sẽ báo 403 "free tier is not available" — dùng Groq thay.
- Combo `free-chat`: GLM-5.2, Kimi K2.7 Code, DeepSeek V4 Pro, gpt-oss-120b — mạnh hơn nhưng KHÔNG gọi tool, chỉ hỏi đáp (`omni chat --model free-chat "..."`).
- API key client cho Claude ở `~/.omniroute/client.key`.

Việc tay (tuỳ chọn):
1. `omni dashboard` → đăng nhập (mật khẩu đầu: `INITIAL_PASSWORD` trong `~/.omniroute/data/.env`), đổi bằng `omni setup --password <mới> --non-interactive`.
2. Muốn ổn định hơn: `omni key gemini|groq|openrouter` dán API key miễn phí, rồi thêm model vào combo `free-code` trên dashboard. KHÔNG kết nối tài khoản Claude/ChatGPT qua OAuth.
3. Ép model khác: `$env:OMNI_MODEL="<combo hoặc provider/model>"` (bash: `export OMNI_MODEL=...`) trước khi chạy `claude-free`.
4. Linux: Chromium cho Cloudflare Playground báo thiếu thư viện thì chạy `sudo npx playwright install-deps chromium`. `lua-language-server` và WezTerm không có trong apt: cài tay.

Lệnh: `omni start|stop|status|dashboard|token|setup-free|key <provider>`. Máy chủ chỉ nghe 127.0.0.1:20128, dữ liệu/secret ở `~/.omniroute` (không vào git). Phiên bản cố định trong `omniroute/omni.ps1`.
Không dùng `claude-free` cho dự án công việc (code đi qua nhà cung cấp bên thứ ba).

Không đồng bộ: đăng nhập (`.credentials.json`), lịch sử, bộ nhớ theo máy, chỉ mục dự án.
