# statusline-quota

Một dòng status cho Claude Code, nhìn là biết đang ở đâu, dùng model gì, còn bao nhiêu quota — kể cả khi bạn dùng nhiều account.

```
candidate-search  ⎇ dev/v1.02  opus5.5 ctx30k/1M 3%  account1 5h31%→15:00 7d40%→Sat | account2 5h0% 7d12%→Wed
```

**Trước đây một ngày tôi gõ `/usage` trong terminal hoặc mở trang usage trên web hơn 10 lần để xem còn bao nhiêu quota. Giờ không cần nữa: con số luôn nằm sẵn dưới mỗi tab.**

Use case chính: mở 5–10 session Claude Code ở các tab khác nhau (Tabby, iTerm, VS Code…), mỗi tab một repo, một branch. Liếc xuống là biết tab này đang làm repo nào, branch nào, context sắp đầy chưa, và account nào còn quota. Đổi account bằng `/login` ở một tab là mọi tab đang mở chuyển theo, status line của tất cả cập nhật theo account mới.

## Vì sao hữu ích

- **Đúng project, đúng branch**: mở 5–10 tab Claude Code cùng lúc vẫn không gõ nhầm tab. Nếu `~/.zshrc` có `alias cs="cd ~/code/candidate-search"` thì hiện tên alias cho ngắn.
- **Model + context (ngữ cảnh đã dùng)**: số token / cửa sổ context thật + % (ví dụ `ctx92k/400k 23%`, đúng cả khi đặt `autoCompactWindow` nhỏ hơn 1M). Chuyển cam ở 200k hoặc 70%, đỏ ở 300k hoặc 90%.
- **Quota 5 giờ và 7 ngày**: % đã dùng + giờ/ngày reset. Xanh < 80%, cam đậm ≥ 80%, đỏ đậm ≥ 95%. Nhiều tab cùng account hiện cùng một số mới nhất; cửa sổ 5h đã qua giờ reset hiện 0%.
- **Nhiều account**: mỗi lần `/login` account khác, số của account cũ được nhớ lại và hiện tiếp sau dấu `|` bằng màu mặc định; chỉ account được gợi ý có màu vàng. Không phải đoán account nào còn quota.
- **Gợi ý đổi account**: `⇄ /login account2` = account đó còn chỗ và reset tuần sớm nhất, nên dùng trước (kèm `(5h reset HH:MM)` nếu cửa sổ 5h của nó đã reset); `⇄ 5h almost out` = account hiện tại đã dùng từ 95%.
- **Nhắc dùng lượt reset tuần một lần** (nếu bạn được tặng): hiện `🔴 USE RESET account1 (7d 96%, 4d0h left)` khi tuần đã dùng ≥ 90% mà còn ≥ 24h mới tự reset — lúc này dùng là được nhiều nhất. Còn dưới 48h là hết hạn thì nhắc dùng luôn để không mất. Chưa tới lúc thì không hiện gì. Dùng xong, script tự nhận ra (% tuần tụt mạnh) và bỏ account đó khỏi danh sách.
- **Mẹo tiết kiệm quota** (tối đa 2): `/clear` khi context lớn hoặc session nghỉ quá 1 giờ, `/clear → /login …` khi đổi account với context từ 50k, và giờ dự kiến cạn quota 5h theo tốc độ hiện tại.

Không gọi API nào, không gửi dữ liệu đi đâu: chỉ đọc JSON mà Claude Code đưa cho status line, cache ở `~/.claude/quota-cache/`.

## Cài đặt (1 lệnh)

Cần `jq` (`brew install jq` hoặc `sudo apt install jq`).

```bash
curl -fsSL https://raw.githubusercontent.com/arecavn/claude-code-tools/main/statusline-quota/install.sh | bash
```

Lệnh này tải `statusline.sh` về `~/.claude/claude-statusline-quota.sh`, backup `~/.claude/settings.json` rồi thêm:

```json
"statusLine": { "type": "command", "command": "~/.claude/claude-statusline-quota.sh", "refreshInterval": 60 }
```

Mở session Claude Code mới là thấy. Gỡ: xoá khối `statusLine` trong `settings.json`.

## Bật nhắc lượt reset (tuỳ chọn)

Tạo `~/.claude/quota-reset-bonus`: dòng đầu là hạn dùng, sau đó mỗi dòng một account (tên trước `@` của email, như trên status line):

```
expires=2026-12-12 23:59
account1
account2
```

Hết hạn hoặc dùng hết thì file không còn tác dụng, xoá cũng được.

## Ghi chú

- Quota chỉ có với account Claude Pro/Max (đăng nhập bằng `/login`); dùng API key thì phần quota hiện `waiting for first response`.
- Số quota xuất hiện sau response đầu tiên của session.
- Ngay sau `/login` đổi account, dòng có thể hiện `7d ?` vài giây vì Claude Code còn giữ số của account trước — script tự bỏ qua để không ghi nhầm.
- Chạy được trên macOS và Linux.
