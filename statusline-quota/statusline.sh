#!/bin/bash
# Claude Code status line: project, git branch, model, context used, 5h + 7d quota of the current
# account, and last known quota of every other account you have logged in with (/login).
in=$(cat)
E=$'\033'
clean() { printf "%s" "$1" | tr -d "\000-\037\177"; }   # strip control chars from names
acct=$(jq -r '.oauthAccount.emailAddress // "?"' "$HOME/.claude.json" 2>/dev/null | cut -d@ -f1); acct=$(clean "$acct")
cache="$HOME/.claude/quota-cache"; mkdir -p "$cache"
now=$(date +%s)

dt() { date -r "$1" +"$2" 2>/dev/null || date -d "@$1" +"$2"; }   # macOS / Linux
fmt() { # pct resets_at [format]
  [ -z "$1" ] && return
  local p=${1%.*} t=""
  [ -n "$2" ] && [ "$2" != 0 ] && t=$(dt "$2" "${3:-%a}")
  local c="${E}[32m"; [ "$p" -ge 80 ] && c="${E}[1;38;5;214m"; [ "$p" -ge 95 ] && c="${E}[1;38;5;196m"
  printf "${c}%s%%${E}[0m→%s" "$p" "$t"
}

f5=$(echo "$in" | jq -r '.rate_limits.five_hour.used_percentage // empty')
r5=$(echo "$in" | jq -r '.rate_limits.five_hour.resets_at // empty')
f7=$(echo "$in" | jq -r '.rate_limits.seven_day.used_percentage // empty')
r7=$(echo "$in" | jq -r '.rate_limits.seven_day.resets_at // empty')
# Right after /login, stdin may still carry the previous account's quota: skip the write when the
# weekly reset equals another account's cached one to the second.
dup=""
for f in "$cache"/*.json; do
  [ -e "$f" ] || continue; [ "$(jq -r .a "$f" 2>/dev/null)" = "$acct" ] && continue
  [ -n "$r7" ] && [ "$(jq -r '.r.seven_day.resets_at // empty' "$f" 2>/dev/null)" = "$r7" ] && dup=1
done
# Keep the last known 5h window when a response omits it (e.g. while the 5h limit is hit).
mine="$cache/$acct.json"
bonus="$HOME/.claude/quota-reset-bonus"
mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }   # Linux / macOS
# One-off weekly reset used: a fresh response (this tab's transcript written < 3 min ago) whose weekly % is 50+
# points below the cache while the cached week is still running. Drop the account from the bonus file and take
# the fresh numbers (the cache otherwise keeps the higher % of the same week).
tp=$(echo "$in" | jq -r '.transcript_path // empty')
if [ -n "$f7" ] && [ -z "$dup" ] && [ -s "$mine" ] && [ -n "$tp" ] && [ -f "$tp" ] && [ $((now - $(mtime "$tp"))) -lt 180 ]; then
  c7=$(jq -r '.r.seven_day.used_percentage // 0' "$mine"); c7r=$(jq -r '.r.seven_day.resets_at // 0' "$mine")
  if [ "${c7r%.*}" -gt "$now" ] && [ $(( ${c7%.*} - ${f7%.*} )) -ge 50 ]; then
    [ -f "$bonus" ] && grep -vxF "$acct" "$bonus" > "$bonus.$$.tmp"; [ -f "$bonus.$$.tmp" ] && mv "$bonus.$$.tmp" "$bonus"
    echo "$(dt "$now" '%d/%m %H:%M') $acct reset used: 7d ${c7%.*}% -> ${f7%.*}%" >> "$cache/reset-bonus.log"
    rm -f "$mine"
  fi
fi
if [ -n "$f7$f5" ] && [ -z "$dup" ]; then
  prev=$(jq -c . "$mine" 2>/dev/null) && [ -n "$prev" ] || prev='{}'
  tmp="$mine.$$.tmp"
  echo "$in" | jq -c --arg a "$acct" --argjson t "$now" --argjson p "$prev" '
    # Idle tabs resend old numbers: within one window usage only grows, and an older window never replaces a newer one.
    def newer($n;$o): if $n == null then $o elif $o == null then $n
      elif $n.resets_at < $o.resets_at then $o
      elif $n.resets_at == $o.resets_at and $n.used_percentage < $o.used_percentage then $o else $n end;
    {a:$a,t:$t,r:(.rate_limits + {five_hour:newer(.rate_limits.five_hour;$p.r.five_hour), seven_day:newer(.rate_limits.seven_day;$p.r.seven_day)} | with_entries(select(.value != null)))}' > "$tmp" && [ -s "$tmp" ] && mv "$tmp" "$mine"
  rm -f "$tmp"
  # Show the cache: an idle tab's own stdin can be behind what other tabs already used.
  if [ -s "$mine" ]; then
    f5=$(jq -r '.r.five_hour.used_percentage // empty' "$mine"); r5=$(jq -r '.r.five_hour.resets_at // empty' "$mine")
    f7=$(jq -r '.r.seven_day.used_percentage // empty' "$mine"); r7=$(jq -r '.r.seven_day.resets_at // empty' "$mine")
    [ -n "$r5" ] && [ "${r5%.*}" -lt "$now" ] && { f5=0; r5=""; }
  fi
fi

out="$acct 5h$(fmt "$f5" "$r5" %H:%M) 7d$(fmt "$f7" "$r7")"
[ -z "$f5$f7" ] && out="$acct quota: waiting for first response"
[ -n "$dup" ] && out="$acct 7d ? (previous account's data)"
hint=""
[ -n "$f5" ] && [ "${f5%.*}" -ge 95 ] && hint=" ${E}[31m⇄ 5h almost out${E}[0m"
[ -n "$f7" ] && [ "${f7%.*}" -ge 95 ] && hint=" ${E}[31m⇄ week almost out${E}[0m"

# Suggest switching: the account whose weekly window resets soonest and still has room (< 95%).
best=""; bestr=9999999999
for f in "$cache"/*.json; do
  [ -e "$f" ] || continue
  a=$(jq -r '.a // empty' "$f" 2>/dev/null); [ -z "$a" ] && continue   # empty/broken cache = unknown, not a fresh week
  p7=$(jq -r '.r.seven_day.used_percentage // 0' "$f"); rr=$(jq -r '.r.seven_day.resets_at // 0' "$f")
  p5=$(jq -r '.r.five_hour.used_percentage // 0' "$f"); r5x=$(jq -r '.r.five_hour.resets_at // 0' "$f")
  [ "$rr" -lt "$now" ] && { p7=0; rr=$((now + 7*86400)); }
  [ "$r5x" -lt "$now" ] && p5=0
  [ "${p7%.*}" -ge 95 ] && continue
  [ "${p5%.*}" -ge 95 ] && continue
  [ "$rr" -lt "$bestr" ] && { best=$a; bestr=$rr; }
done
login=""
if [ -z "$hint" ] && [ -n "$best" ] && [ "$best" != "$acct" ]; then
  br5=$(jq -r '.r.five_hour.resets_at // 0' "$cache/$best.json")
  why=""; [ "${br5%.*}" -gt 0 ] && [ "${br5%.*}" -lt "$now" ] && why=" (5h reset $(dt "$br5" %H:%M))"
  login="/login $(clean "$best")$why"
fi

# Other accounts: default colour at any %; yellow only for the one to switch to.
plain() { # pct resets_at [format]
  local t=""; [ -n "$2" ] && [ "$2" != 0 ] && t=$(dt "$2" "${3:-%a}")
  printf "%s%%%s" "${1%.*}" "${t:+→$t}"
}
for f in "$cache"/*.json; do
  [ -e "$f" ] || continue
  o=$(jq -r '.a // empty' "$f" 2>/dev/null); [ -z "$o" ] && continue
  [ "$o" = "$acct" ] && continue
  if [ "$(jq -r '.r.seven_day // empty' "$f")" = "" ]; then seg="$(clean "$o") 7d ?"
  else
    o5=$(jq -r '.r.five_hour.used_percentage // empty' "$f"); o5r=$(jq -r '.r.five_hour.resets_at // 0' "$f")
    o7=$(jq -r '.r.seven_day.used_percentage // empty' "$f"); o7r=$(jq -r '.r.seven_day.resets_at // 0' "$f")
    [ "$o5r" -lt "$now" ] && { o5=0; o5r=""; }
    [ "${o5%.*}" -lt 95 ] && o5r=""   # its 5h reset time matters only while that window is full
    [ "$o7r" -gt 0 ] && [ "$o7r" -lt "$now" ] && { o7=0; while [ "$o7r" -lt "$now" ]; do o7r=$((o7r + 7*86400)); done; }
    seg="$(clean "$o") 5h$(plain "${o5:-0}" "$o5r" %H:%M) 7d$(plain "${o7:-0}" "$o7r")"
  fi
  [ "$o" = "$best" ] && seg="${E}[33m${seg}${E}[0m"
  out="$out | $seg"
done

# Project: shell alias that cd's into the project root (from ~/.zshrc / ~/.bashrc) or folder name,
# plus the current subfolder when Claude has cd'ed below the root.
dir=$(echo "$in" | jq -r '.workspace.current_dir // .cwd // empty')
root=$(echo "$in" | jq -r '.workspace.project_dir // empty')
[ -z "$root" ] && root="$dir"
proj=""
if [ -n "$root" ]; then
  al=$(grep -hE "^alias [A-Za-z0-9_-]+=[\"']cd ${root//\//\\/}/?[\"']\$" "$HOME/.zshrc" "$HOME/.bashrc" 2>/dev/null | head -1 | sed -E 's/^alias ([^=]+)=.*/\1/')
  name=$(clean "${al:-$(basename "$root")}")
  [ -n "$dir" ] && [ "$dir" != "$root" ] && name="$name($(clean "$(basename "$dir")"))"
  proj="${E}[36m${name}${E}[0m  "
fi

br=""
[ -n "$dir" ] && b=$(git -C "$dir" branch --show-current 2>/dev/null) && b=$(clean "$b") && [ -n "$b" ] && br="${E}[34m⎇ ${b}${E}[0m  "

model=$(echo "$in" | jq -r '.model.display_name // .model.id // empty'); model=$(clean "$model" | tr '[:upper:]' '[:lower:]' | tr -d ' ')   # "Opus 5.5" -> "opus5.5"
cx=$(echo "$in" | jq -r '.context_window.used_percentage // empty')
mi=""
[ -n "$model" ] && mi="${E}[35m${model}${E}[0m"
ck=0
if [ -n "$cx" ]; then
  # used_percentage is against the effective window (e.g. an autoCompactWindow of 400k), while context_window_size
  # can still say 1M: take tokens from current_usage and infer the window from tokens / %, snapped to 200k/400k/1M.
  size=$(echo "$in" | jq -r '.context_window.context_window_size // 200000'); cp=${cx%.*}
  tok=$(echo "$in" | jq -r '.context_window.current_usage | if . == null then empty else (.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0) end')
  win=$size
  if [ -n "$tok" ] && [ "$tok" -gt 0 ] && [ "$cp" -gt 0 ]; then
    w=$((tok * 100 / cp)); win=200000
    for c in 400000 1000000; do d1=$((w - win)); d1=${d1#-}; d2=$((w - c)); d2=${d2#-}; [ "$d2" -lt "$d1" ] && win=$c; done
  fi
  [ -z "$tok" ] && tok=$((cp * win / 100))
  ck=$((tok / 1000)); wl="$((win / 1000))k"; [ "$win" -ge 1000000 ] && wl="$((win / 1000000))M"
  # Coloured by tokens too: every turn resends them, so 200k+ is costly whatever the window.
  cc="${E}[32m"; { [ "$ck" -ge 200 ] || [ "$cp" -ge 70 ]; } && cc="${E}[1;38;5;214m"; { [ "$ck" -ge 300 ] || [ "$cp" -ge 90 ]; } && cc="${E}[1;38;5;196m"
  mi="$mi ${cc}ctx${ck}k/${wl} ${cp}%${E}[0m"
fi
[ -n "$mi" ] && mi="$mi  "

# Tips (at most 2, no tokens spent): clear a big or stale context, switch account, 5h pace.
tips=()
idle=0
[ -n "$tp" ] && [ -f "$tp" ] && idle=$(( (now - $(mtime "$tp")) / 60 ))
# Another account has its own prompt cache, so a big context is rewritten in full after /login.
[ -n "$login" ] && [ "$ck" -ge 50 ] && login="/clear → $login"
if [ "$ck" -ge 60 ] && [ "$idle" -ge 60 ]; then tips+=("/clear (idle ${idle}m, 1h cache expired)")
elif [ "$ck" -ge 200 ]; then tips+=("/clear if starting a new task (${ck}k)"); fi
[ -n "$login" ] && tips+=("⇄ $login")
# Pace: the 5h window runs out before its reset at the average speed so far.
if [ -n "$f5" ] && [ -n "$r5" ] && [ "${f5%.*}" -ge 20 ] && [ "${f5%.*}" -lt 95 ]; then
  used=$((now - (${r5%.*} - 18000)))
  if [ "$used" -ge 1200 ]; then
    dry=$((${r5%.*} - 18000 + used * 100 / ${f5%.*}))
    [ "$dry" -lt "$((${r5%.*} - 900))" ] && tips+=("5h runs out ~$(dt "$dry" %H:%M)")
  fi
fi
# One-off weekly reset (file quota-reset-bonus: "expires=YYYY-MM-DD HH:MM", then one account per line).
# Worth most when the week is nearly used up and its natural reset is still far: use at 7d >= 90% with >= 24h
# to the natural reset; from 48h before expiry use it anyway, else it is lost. Hidden until then.
ex=$(sed -n 's/^expires=//p' "$bonus" 2>/dev/null)
exs=$(date -j -f "%Y-%m-%d %H:%M" "$ex" +%s 2>/dev/null || date -d "$ex" +%s 2>/dev/null)
use=()
if [ -n "$exs" ] && [ "$now" -lt "$exs" ]; then
  while IFS= read -r a; do
    case "$a" in ''|expires=*) continue;; esac
    f="$cache/$a.json"; p=0; rr=0
    [ -s "$f" ] && { p=$(jq -r '.r.seven_day.used_percentage // 0' "$f"); rr=$(jq -r '.r.seven_day.resets_at // 0' "$f"); }
    p=${p%.*}; rr=${rr%.*}; [ "$rr" -lt "$now" ] && p=0
    h=$(( (rr - now) / 3600 ))
    if [ "$p" -ge 90 ] && [ "$h" -ge 24 ]; then use+=("$(clean "$a") (7d ${p}%, $((h / 24))d$((h % 24))h left)")
    elif [ $(( (exs - now) / 3600 )) -lt 48 ]; then use+=("$(clean "$a") (expires $(dt "$exs" %d/%m))")
    fi
  done < "$bonus"
fi
[ ${#use[@]} -gt 0 ] && tips=("🔴 USE RESET ${use[0]}${use[1]:+ + ${use[1]}}" "${tips[@]}")
[ ${#tips[@]} -gt 0 ] && hint="$hint ${E}[33m${tips[0]}${tips[1]:+ · ${tips[1]}}${E}[0m"

printf "%s\n" "$proj$br$mi$out$hint"
