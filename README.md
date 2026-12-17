# optimize-claude (Claude Code setup)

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
- Combo `free-code` (mặc định của `claude-free`, nguồn sự thật là `omniroute/omni.sh`, `omni setup-free` tạo lại). Chiến lược `priority`: thử từ trên xuống, model lỗi/hết quota thì tự chuyển model kế (mỗi request chọn lại từ đầu, lịch sử hội thoại được gửi kèm nên model sau làm tiếp được). Chỉ gồm model gọi tool được (đã thử 2026-12-17):

  | # | Model | Nguồn | Ghi chú |
  |---|-------|-------|---------|
  | 1 | `ofm/deepseek-v4.1-flash-free` | Our Free Model | mặc định, tốt nhất theo đánh giá thực tế |
  | 2 | `ofm/mimo-v2.6-flash-free` | Our Free Model | |
  | 3 | `ofm/deepseek-v4-flash-free` | Our Free Model | |
  | 4 | `ofm/nemotron-3.5-super-vl-free` | Our Free Model | |
  | 5 | `ofm/big-pickle` | Our Free Model | |
  | 6 | `openrouter/z-ai/glm-5.3:free` | OpenRouter | hay bị cooldown/giới hạn tốc độ |
  | 7 | `openrouter/recursive/flint-v1.1:free` | OpenRouter | |
  | 8 | `openrouter/nvidia/nemotron-3-ultra-550b-a55b:free` | OpenRouter (`omni key openrouter`) | ~50 lượt/ngày |
  | 9 | `openrouter/nvidia/nemotron-3.5-super-vl:free` | OpenRouter | |
  | 10 | `gemini/gemini-3-flash-preview` | Google AI Studio (`omni providers add gemini`) | dự phòng cuối |
  | 11 | `gemini/gemini-3.1-flash-lite` | Google AI Studio | dự phòng cuối |

  5 model `ofm/*` chỉ có khi tồn tại `~/our-free-model`. Đã bỏ `ddgw/mistral-small-2603` (DuckDuckGo chặn bot: 418 `ERR_CHALLENGE`) và Groq. Gemini 2.5 không còn cấp cho key mới, `gemini-3.1-pro` hết quota gói free. Dùng Gemini: key từ aistudio.google.com/apikey, thêm bằng `printf '%s' <key> | omni providers add gemini --name gemini-aistudio --credential-stdin`. Lệnh phụ (đặt tiêu đề...) đi qua cùng combo. Ép dùng 1 combo khác: `OMNI_MODEL=<combo> claude-free` (alias opus/sonnet/haiku tự theo `OMNI_MODEL`; combo mới phải có trong `availableModels` của `omniroute/claude-free-settings.json`).
- `claude-free` chạy prompt gọn: bỏ plugin/hook/MCP/slash command (`--setting-sources project,local --strict-mcp-config --disable-slash-commands`), tool Read/Edit/Write/Bash/Glob/Grep, quy tắc ngắn `claude/free-rules.md` qua `~/.claude-free/CLAUDE.md`. KHÔNG dùng `--bare`: nó bật CLAUDE_CODE_SIMPLE=1, chỉ còn Bash/Edit/Read (mất Write/Glob/Grep). Prompt vẫn > 8k token/phút của Groq nên Groq chỉ là dự phòng cuối. Cần đầy đủ: `$env:OMNI_FULL=1` (bash: `OMNI_FULL=1 claude-free ...`). Nén Caveman/RTK đã thử: không giảm token, làm hỏng việc → tắt. Gặp 413/429/503 thì đợi 1 phút.
- Our Free Model (do user yêu cầu, 2026-11-30): plugin dsh chạy chế độ độc lập ở `~/our-free-model`, cổng 127.0.0.1:18900, nối vào OmniRoute với tiền tố `ofm/`; đứng đầu `free-code` (DeepSeek V4.1 Flash, Big Pickle). `omni start` tự bật nó. Lưu ý: nhánh miễn phí giả làm ứng dụng OpenCode, có thể bị chặn bất cứ lúc nào; KHÔNG đăng nhập các "kênh tài khoản". Cài trên máy mới: `git clone --depth 1 https://github.com/Ebony-Vinyl/dsh-our-free-model ~/our-free-model`, `npm ci --ignore-scripts` trong đó, `npm i -g bun --prefix ~/.local` (không cần sudo), chạy `omni start`, rồi tạo node OpenAI-compatible (tiền tố `ofm`, base URL `http://127.0.0.1:18900/v1`) trên dashboard và dán `forwardKey` trong `~/.our-free-model/settings.json`.
- Gemini: tài khoản không đủ điều kiện gói miễn phí sẽ báo 403 "free tier is not available" — dùng Groq thay.
- Combo `free-chat` (cho `omni chat`): `ofm/deepseek-v4.1-flash-free`, `ofm/mimo-v2.6-flash-free` (nếu có Our Free Model), rồi Cloudflare `gpt-oss-120b`, `deepseek-v4-pro`, `glm-5.2`, `kimi-k2.7-code`. Nhóm Cloudflare mạnh nhưng KHÔNG gọi tool, chỉ hỏi đáp (`omni chat --model free-chat "..."`).
- API key client cho Claude ở `~/.omniroute/client.key`.

Việc tay (tuỳ chọn):
1. `omni dashboard` → đăng nhập (mật khẩu đầu: `INITIAL_PASSWORD` trong `~/.omniroute/data/.env`), đổi bằng `omni setup --password <mới> --non-interactive`.
2. Muốn ổn định hơn: `omni key gemini|groq|openrouter` dán API key miễn phí, rồi thêm model vào combo `free-code` trên dashboard. KHÔNG kết nối tài khoản Claude/ChatGPT qua OAuth.
3. Ép model khác: `$env:OMNI_MODEL="<combo hoặc provider/model>"` (bash: `export OMNI_MODEL=...`) trước khi chạy `claude-free`.
4. Linux: Chromium cho Cloudflare Playground báo thiếu thư viện thì chạy `sudo npx playwright install-deps chromium`. `lua-language-server` và WezTerm không có trong apt: cài tay.

Lệnh: `omni start|stop|status|dashboard|token|setup-free|key <provider>`. Máy chủ chỉ nghe 127.0.0.1:20128, dữ liệu/secret ở `~/.omniroute` (không vào git). Phiên bản cố định trong `omniroute/omni.ps1`.
Không dùng `claude-free` cho dự án công việc (code đi qua nhà cung cấp bên thứ ba).

Không đồng bộ: đăng nhập (`.credentials.json`), lịch sử, bộ nhớ theo máy, chỉ mục dự án.
