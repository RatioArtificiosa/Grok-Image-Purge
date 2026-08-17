# 🔥 Grok Image Purge

[![Windows](https://img.shields.io/badge/Windows-10%20%2F%2011-0078D6?logo=windows&logoColor=white)](https://github.com/RatioArtificiosa/Grok-Image-Purge)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20STA-5391FE?logo=powershell&logoColor=white)](https://github.com/RatioArtificiosa/Grok-Image-Purge)
[![Python](https://img.shields.io/badge/Python-3.10%2B-3776AB?logo=python&logoColor=white)](https://github.com/RatioArtificiosa/Grok-Image-Purge)
[![License: MIT](https://img.shields.io/badge/License-MIT-22c55e.svg)](LICENSE)
[![Scope](https://img.shields.io/badge/Touches-Grok%20sessions%20only-111827)](https://github.com/RatioArtificiosa/Grok-Image-Purge)

**Purge old Grok Build session images. Replace them with Windows symlinks. Throttle the recap upload pipe. So you can actually get work done instead of watching “retrying” every thirty seconds.**

> Your project files on `E:\` (or anywhere else) are never the target.  
> This tool only touches `~\.grok` session data: pictures, recap snapshots, and the upload throttle.

---

## 🚨 Let’s cut through the polite corporate fluff

Right now, as you read this, Grok Build is not “being a bit slow.”

It is fighting two wars at once.

War one: the **chat** you are trying to use. That traffic lives on **Cloudflare**. `cli-chat-proxy.grok.com`. `api.x.ai`. Addresses like `104.18.x` and `2606:4700::`.

War two: a silent **recap / telemetry upload** to **Google Cloud Storage**. `storage.googleapis.com`. A queue that, on one real machine, hit **11.4 GB pending**. Resource Monitor lights up. The uplink saturates. The chat you paid for starts saying **retrying**.

Most people blame the internet.

Most people blame “too many files in the folder.”

Most people blame `config.toml`.

**That is hope marketing.**

Hope is not a strategy.

Here is the cold truth.

Only a tiny slice of this mess is “the model is thinking.” The rest is **pictures you already sent**, still sitting in `chat_history.jsonl` as giant `data:image/...;base64,` bombs, plus **local recap JSON copies** that Grok keeps trying to ship upstream, plus **five Grok windows** you thought you closed, plus **ghost rows** in `active_sessions.json`, plus **MCP OAuth** dying in the corner.

This repo is the machine we built after living that night.

Not a vibe.  
Not a “please restart your PC” article.  
A tray widget, a Python surgeon, a Windows QoS cap, a Pause button that actually stops the current upload, and a janitor that will not let recaps grow into a second hard drive.

**Boom.**

---

## 🎯 Who this is for

You, if any of this is already in your mouth:

- Four Grok Build windows say **retrying**. One chat still works. You do not know why.
- Resource Monitor shows a fat **Send** bar and you swear you are not uploading anything.
- You pasted screenshots, PDFs-as-images, or Imagine outputs, and the session now feels radioactive.
- You turned **privacy / coding data retention** off and still see uploads.
- The phone or the ISP brochure shows a fat pipe. This workstation still chokes on upload. The pretty number is not the bottleneck. This box is.
- You tried to “just delete the pictures” and Grok still has them in the JSONL.
- You closed chats and the tool still said **5 live sessions**.
- You are terrified of a Purge button after one misclick nuked more than you meant.

If that is you: stay. This README is the full war diary and the exact blueprint.

---

## 📚 Table of contents

- [The night the uplink died](#-the-night-the-uplink-died)
- [What it was not](#-what-it-was-not)
- [The two pipes](#-the-two-pipes-this-is-the-whole-game)
- [Problem → Solution index](#-problem--solution-index)
- [Every problem, the cure, and the code](#-every-problem-the-cure-and-the-code)
- [What you get (the stack)](#-what-you-get-the-stack)
- [How a purge actually works](#-how-a-purge-actually-works)
- [The tray, button by button](#-the-tray-button-by-button)
- [Behind the scenes (no button)](#-behind-the-scenes-no-button)
- [File map](#-file-map)
- [Install on Windows](#-install-on-windows)
- [CLI reference](#-cli-reference)
- [Scheduled tasks and autostart](#-scheduled-tasks-and-autostart)
- [Safety contract](#-safety-contract)
- [FAQ / objection crush](#-faq--objection-crush)
- [Troubleshooting](#-troubleshooting)
- [Tokens, PDFs, video, and what still costs you](#-tokens-pdfs-video-and-what-still-costs-you)
- [The three layers of memory](#-the-three-layers-of-memory)
- [Engineering scars (so you do not repeat them)](#-engineering-scars-so-you-do-not-repeat-them)
- [Verify it is actually working](#-verify-it-is-actually-working)
- [Search terms (if you Googled here)](#-search-terms-if-you-googled-here)
- [What we will never do](#-what-we-will-never-do)
- [License](#-license)

---

## 🌑 The night the uplink died

A Grok Build session on a real Windows box started refusing to stay connected.

Four windows: **retrying**.  
One window: still talking.

The obvious suspects lined up like they always do.

1. “Is the internet down?”
2. “Is the project folder too big?”
3. “Did I break `config.toml`?”

We checked.

Internet was up.  
The project on `E:\` was not being uploaded as a zip of your life.  
The TOML was not the detonator.

Then Resource Monitor told the truth.

**Send** was fat. Not receive. Send.

Something on this PC was pushing hard to Google storage while the chat tried to live on Cloudflare.

We opened the live session events.

One chat (`website-tests`) was sitting on:

| Signal | What it said |
|--------|----------------|
| `contextTokensUsed` | **212,255 / 500,000** |
| `compactionCount` | **14** |
| `totalTokensBeforeCompaction` | **5,293,432** |
| `gcsQueuePendingBytes` | **~11.4 GB** |

Read that last line again.

**Eleven point four gigabytes** sitting in a **GCS upload queue**. That is not “a few screenshots.” That is a truck.

Five `grok.exe` processes were alive. Some folders you had already closed still had rows in `~\.grok\active_sessions.json`. MCP servers (Cloudflare, Figma, Sentry, Stripe) were failing OAuth in the background. Chrome DevTools was the one plugin that still earned its keep.

The chat you were in was not “too many files in the repo.”

The chat was drowning in **its own history**: images on disk under `sessions\...\assets` and `images`, plus **base64 blobs inside `chat_history.jsonl`**, plus **recap_requests** JSON snapshots Grok keeps making so it can compact and upload.

Compaction does **not** mean the pictures are gone.

Compaction means the **live window** got summarized. The disk still has the bombs. The recap pipeline still wants to ship copies. The next message can still drag a museum of old screenshots back into the request.

People ask: “How does anyone ship a large program if I cannot send a few images?”

Here is the answer this repo exists to print in stone:

**You can send the images.**  
**You cannot leave them living inside the session forever as raw pixels and still expect a consumer uplink and a 200K-token live tail to stay polite.**

We built a sidecar.

Pictures older than N hours move to `~\.grok\image-sidecar\...`.  
A **Windows symlink** sits in the old path so anything still looking for `sessions\...\images\foo.png` still finds it.  
`data:image` blobs get extracted to `image-sidecar\...\blobs\` and the JSONL line becomes `[image archived] C:\...\file.png`.  
Recap snapshots get deleted on the same clock, once we stopped a leftover `.lock` file from vetoing the whole delete.  
The **recap upload pipe** gets a **4.5 Mbps ceiling** (30% of a conservative 15 Mbps assume, so chat still has room). Chat stays on Cloudflare. Uncapped.

Then we put it in the **system tray**, because a tool you have to remember to run is a tool you will not run.

---

## ❌ What it was not

Write this on the wall before you delete a config file.

| Suspect | Verdict | Why |
|---------|---------|-----|
| The internet is down | **No** | A speed test still returned a live pipe. It was **busy**, not dead. |
| Too many files in the project folder | **No** | Grok does not upload your entire `E:\` tree as the chat. The pain was **session assets + JSONL + recaps**. |
| `config.toml` syntax | **No** | Config was readable. The live damage was process count, MCP OAuth, history size, and GCS. |
| “Grok is just thinking” | **Partly** | The model was working. The **upload queue** was the thing saturating Send. |
| RAM shown in Resource Monitor = tokens to the model | **No** | `gcsQueuePendingBytes` is a **disk/network queue**, not “5.9 GB of prompt in VRAM.” |
| Recaps are your prompt-cache discount | **No** | `recap_requests` are **local compact snapshots**. They are not the billed Anthropic/OpenAI-style prompt cache. Deleting old ones does not delete your “discount.” It deletes copies Grok already made. |
| Blocking `1e100.net` / Cloudflare will save you | **Disaster** | That is the **chat**. Block it and Grok Build dies. We throttle **storage.googleapis.com**, not Cloudflare. |
| Privacy toggle off = no uploads | **No** | `[telemetry] trace_upload` is a **different switch**, read when a **new** Grok process starts. Pause for the *current* job is QoS + firewall. |

---

## 🧬 The two pipes (this is the whole game)

If you remember one diagram, remember this.

```
┌─────────────────────────────────────────────────────────────────┐
│                        grok.exe  (same process)                  │
│                                                                  │
│   PIPE A  Chat / tools / streaming                               │
│   Hosts:  cli-chat-proxy.grok.com    api.x.ai                    │
│   Edge:   Cloudflare  104.18.x / 2606:4700::                     │
│   Rule:   NEVER cap this. NEVER firewall this.                   │
│                                                                  │
│   PIPE B  Recaps / traces / GCS                                  │
│   Hosts:  storage.googleapis.com                                 │
│           storage.l.googleusercontent.com                        │
│   Edge:   Google  34.x  35.x  104.154  142.250  192.178  2607:f8b0 │
│   Rule:   Cap at 4.5 Mbps. Pause = firewall + 0.8 Mbps QoS.      │
└─────────────────────────────────────────────────────────────────┘
```

Windows QoS is **destination prefix**, not “be nice to this app.”

That is why `set-grok-upload-cap.ps1` (cap **all of `grok.exe`**) is in the repo as a **warning**, not the default. It would throttle **chat and recaps together**. You do not want that.

The default machine is `set-grok-gcs-cap.ps1`.

Destination list only. Chat stays fast. Recaps wait in line.

---

## 🧭 Problem → Solution index

Jump. Search. Steal the row that matches the pain in your chest.

| ID | The problem you feel | The cure in this repo | Primary code |
|----|----------------------|-----------------------|--------------|
| P01 | Windows say **retrying** | Diagnose pipes. Kill extra `grok.exe`. Cap GCS. Purge old images/recaps. | whole machine |
| P02 | “Is it my TOML?” | Stop editing Grok’s brain. Fix session bulk + QoS. | README, not `config.toml` |
| P03 | “Is it too many project files?” | Scope is `~\.grok\sessions` only | `archive-session-images.py` |
| P04 | Five Grok processes, three windows | Live = **running `grok.exe` PID**, not a stale JSON row | `load_live_ids`, tray `Get-OpenChats` |
| P05 | MCP OAuth red (Cloudflare/Figma/Sentry) | Disable/remove those plugins. Keep DevTools if you need it. | ops, not this tool |
| P06 | Old screenshots still tax every message | Move files + strip `data:image` from JSONL | `move_files`, `strip_node` |
| P07 | Base64 blobs inside history | Extract to sidecar `blobs/`, leave a pointer | `decode_data_url`, `save_blob` |
| P08 | “Just delete the images” breaks the chat | **Archive + symlink**, never a silent delete | `link_back`, `restore_links` |
| P09 | Compaction to 25K and the chat still feels huge | Compaction ≠ disk clean. Purge the disk copies. | `process_session` |
| P10 | GCS queue in the gigabytes | 4.5 Mbps QoS + Pause firewall + recap delete | `set-grok-gcs-cap.ps1` |
| P11 | “Are recaps my cache?” | No. They are snapshots. Safe to drop when old. | `delete_old_recaps` |
| P12 | Brochure/phone speed vs this box | Cap is **30% of a conservative 15 Mbps = 4.5**, not 30% of the fattest number in the house | `set-grok-gcs-cap.ps1` |
| P13 | Tempted to block Google/Cloudflare | Split the pipes. Never touch `104.18` / `2606:4700` | prefix lists |
| P14 | Privacy off, uploads still happening | `trace_upload` + QoS. Pause hits the **current** job. | `set-grok-trace-upload.ps1` |
| P15 | Ghost chats in the list | Prune only when **every** listed open chat is closed | `--prune-ghosts` |
| P16 | Purge now deleted the wrong chats | Selection wins. Confirm if nothing selected. Auto never touches live. | tray `Run-Purge` |
| P17 | Symlinks look like 0-byte files | That is a reparse point. Explorer lies. The bytes live in the sidecar. | `os.symlink` |
| P18 | Open chat cannot find an image | Restore missing links from the sidecar before each purge | `restore_links` |
| P19 | Two PowerShell hosts, two tray icons | Mutex + process check **before** STA spawn | tray + `ensure-*.vbs` |
| P20 | No tray icon (pwsh / MTA) | Force Windows PowerShell **5.1 -STA** | `grok-image-purge-tray.ps1` |
| P21 | Pause does nothing until restart | Pause = GCS **firewall + 0.8 Mbps** now. `trace_upload` is for new windows. | GIP-01 |
| P22 | Recaps bypass the cap (192.178) | Live DNS + `192.178/16` + IP cache + 9am/9pm refresh | GIP-02 |
| P23 | Rewriting a live `chat_history.jsonl` | Live or locked history is **never** rewritten | GIP-04 |
| P24 | Recaps never delete (stale `.lock`) | Locks block **history rewrite**, not recap unlink | GIP-07 |
| P25 | Auto vs Skip vs highlight confusion | Auto = closed only. Highlight = Purge selected. Status line says it. | tray hints |
| P26 | Watchdog thinks the tray is up (false) | Match `-File ...grok-image-purge-tray.ps1` only | GIP-03 fix |
| P27 | Live chats grow recaps forever | Hourly **1 GB janitor**, 3 hour preference, 30 min grace | GIP-08 |
| P28 | Resume said 45 Mbps | Labels locked to **4.5 Mbps** | tray strings |
| P29 | Tray dies on reboot / crash | Startup shortcut + logon task + 3 minute watchdog | `install-*.ps1` |
| P30 | Speed test changing the cap | Speed test is **display only**. Cap stays 4.5. | `Run-SpeedTest` |

---

## 🛠️ Every problem, the cure, and the code

Each block is the same weapon: **Problem. Solution. How the code does it.**

If you have the same scar, this is how you search GitHub at 1 a.m. and actually find the answer.

---

### P01 — Four connections say retrying 😵

**Problem.**  
Grok Build windows sit on “retrying.” You still have one chat that talks. You start flipping Wi-Fi, VPN, DNS, TOML, plugin packs. The clock bleeds.

**Solution.**  
Treat it as a **systems** problem, not a prompt problem. Count `grok.exe`. Read `active_sessions.json`. Read the session’s last signals (`gcsQueuePendingBytes`, `contextTokensUsed`, `compactionCount`). Separate MCP auth failures from model API failures. Then cut bulk (images/recaps) and cap pipe B.

**How the code solves it.**  
This repo does not patch Grok’s binary. It removes the **fuel** (old pixels and recap JSON) and puts a **governor** on GCS. The tray is the daily control surface so you do not need a forensic night every time.

---

### P02 — “I must have broken config.toml” 📄

**Problem.**  
When an AI tool misbehaves, everyone opens the config. You will too. You will stare at `[telemetry]`, model names, MCP blocks. You will almost ship a worse TOML.

**Solution.**  
Leave Grok’s model and chat config alone. The only TOML this tool writes is `trace_upload` when you click **Pause recap upload**, plus the user env `GROK_TELEMETRY_TRACE_UPLOAD`.

**How the code solves it.**  
`set-grok-trace-upload.ps1` regex-replaces a single key under `[telemetry]`. It does not rewrite your MCP list, your model, or your privacy block. Product files on `E:\` are out of scope. Always.

---

### P03 — “The folder has too many files” 📁

**Problem.**  
A giant repo *feels* like the reason a coding agent chokes. File count in the workspace is a real context cost for *tools*. It is not why Resource Monitor’s **Send** bar is pegged to `storage.googleapis.com`.

**Solution.**  
Purge **session** images, not the project. The surgeon walks `~\.grok\sessions\**\summary.json` parents only.

**How the code solves it.**  
`iter_session_dirs()` finds sessions. `collect_image_files()` only looks in each session’s `assets/` and `images/`. Your Blender file, your WAV, your Next app: untouched.

---

### P04 — “It says 5 live chats. I have 3 windows.” 👻

**Problem.**  
`active_sessions.json` keeps rows after you close a window. PIDs die. The JSON does not. A naive tool treats ghosts as sacred live chats and refuses to clean them. Or worse, it treats them as dead and rewrites a file Grok still has open.

**Solution.**  
Live means: that PID is **running** and the process name is **`grok.exe`**. Token match, not substring (`9748` must not match `19748`).

**How the code solves it.**  
Python `_pid_is_running()` shells `tasklist /FI PID eq …` and requires `grok.exe` plus a regex token boundary. The tray `Get-OpenChats` uses `Get-Process -Id` and skips dead PIDs. Ghost **count** is shown. Ghost **rows are only deleted** when the open-chat list is empty (`--prune-ghosts`). You asked for that rule. It is the law.

---

### P05 — MCP OAuth on fire (Cloudflare, Figma, Sentry, Stripe) 🔌

**Problem.**  
Four Cloudflare-family MCP servers spinning OAuth. Figma. Sentry. Stripe. `grok mcp doctor` hanging. The TUI shows retrying and you think the **model** is down.

**Solution.**  
That is **plugin auth**, not the LLM. Remove what you do not need. Keep **Chrome DevTools** if you actually use the browser. This repo does not edit `mcp_credentials.json` for you, because that is your login surface.

**How the code solves it.**  
It does not. On purpose. Mixing credential surgery into an image-purge tool is how you brick a workday. The README is the map. The tray is the bandwidth and bulk weapon.

---

### P06 — Images you sent hours ago still tax the session 🖼️

**Problem.**  
You dropped 40 PDF screenshots. You compacted 14 times. The live number dropped. The next message still feels like dragging a piano. Why?

Because compaction summarizes the **window**. It does not vacuum `chat_history.jsonl`. It does not move `assets/image-….png`. A later turn can still pull those paths or those tokens back in.

**Solution.**  
After N hours (you pick the number), **move** the image files to a sidecar and leave a symlink. Optionally strip inline base64 out of the JSONL on **closed** chats.

**How the code solves it.**  
`collect_image_files(session, cutoff)` uses file `mtime`. `move_files` `shutil.move`s to `~\.grok\image-sidecar\<encoded-cwd>\<session-id>\...` then `link_back`. `INDEX.csv` in that sidecar folder logs `utc,kind,source,sidecar` so you can always find the picture.

---

### P07 — `data:image/png;base64,iVBOR...` monsters in the JSONL 🧬

**Problem.**  
Some images never became files. They live **inside the history line** as a data URL. A single paste can be megabytes of ASCII. Your editor weeps. The recap copy weeps harder.

**Solution.**  
Walk the JSON. When you see `type: image` + `url: data:image/...` or a bare `data` field, decode it, write `sidecar\blobs\<name>-<sha256-16><ext>`, replace the node with `[image archived] <path>`.

**How the code solves it.**  
`strip_node` is recursive over lists and dicts. `decode_data_url` and `decode_bare_b64` refuse tiny junk (`< 80` chars, `< 32` decoded bytes). `rewrite_jsonl` skips lines that contain none of `data:image/`, `"type":"image"`, or the session path, so a 500 MB JSONL is not fully parsed line-by-line as JSON unless it has to be. Write goes to `*.tmp` then `os.replace`.

---

### P08 — “Just delete them” and the agent dies 💥

**Problem.**  
You delete the PNG. The chat still has the path. The next tool call: `failed to read image`. You did not save tokens. You saved a landmine.

**Solution.**  
Never delete. **Archive + symlink.** If symlink creation is denied (policy), fall back to a copy so the path still works.

**How the code solves it.**  
`link_back(src, dest)` tries `os.symlink(dest, src)`. On `OSError`, `shutil.copy2`. `restore_links` walks the sidecar at the **start** of every session process and puts back any missing link. That is how a chat that lost its pointers after an early purge got 1,480 links restored.

Explorer will show a symlink as **0 bytes**. That is Windows being Windows. The real bytes are in the sidecar. Open the sidecar folder from the tray.

---

### P09 — Compaction lied to your feelings 🧮

**Problem.**  
Dashboard says compacted back toward 25K. You feel safe. You send another screenshot. The session still behaves like a hoarder.

**Solution.**  
Believe **disk** and **queue**, not the emotional afterglow of a compact. Purge files older than your hours. Strip blobs on closed chats. Kill old recaps.

**How the code solves it.**  
The Python report line is the scoreboard:

```
TOTAL files=…  blobs=…  recaps=…  sessions_rewritten=…  live_skipped=…
```

If those numbers are zero and you still have 400 MB of `recap_requests`, you are looking at a **live** chat Auto will not touch, or you are under the 1 GB janitor cap. That is a feature, not a silent failure.

---

### P10 — The 11.4 GB GCS queue 🚚

**Problem.**  
`gcsQueuePendingBytes` in the millions-of-millions. Resource Monitor Send pegged. Chat on Cloudflare starts retrying because the **same PC** has one uplink and the recap truck is in the left lane.

**Solution.**  
Do not cap `grok.exe` as a process. Cap **destinations** that are storage. 30% of a **conservative 15 Mbps** assume = **4.5 Mbps**, so the conversation still has air. Pause adds a firewall on storage-ish ranges so the *current* job stops now.

**How the code solves it.**  
`set-grok-gcs-cap.ps1` builds:

- Static prefixes: `34.3/16`, `34.144/16`, `34.149/16`, `34.153/16`, `35.186/16`, `35.190/16`, `104.154/16`, `142.250/15`, `172.217/16`, `192.178/16`, `2607:f8b0::/32`
- Live A/AAAA from `storage.googleapis.com` and `storage.l.googleusercontent.com`
- Cache file `gcs-ip-cache.txt` if DNS is down next time

Creates `GrokGcsCap_01…N` at `ThrottleRate = 4500000` bits/s.

On `-Pause`: also `GrokGcsBlock_*` outbound **Block** on storage-ish ranges + today’s live IPs. **Not** `142.250/15` or `172.217/16` on the firewall, so Chrome’s normal Google web is not hard-killed. **Never** `104.18/16` or `2606:4700::/32`.

Morning 09:00 and evening 21:00 scheduled tasks re-apply `-LinkMbps 15 -Percent 30`.

---

### P11 — Recaps are not your token-cache coupon 🎟️

**Problem.**  
Someone (hi) will tell you recaps are “the cache” and you will refuse to delete them because you think you are lighting money on fire.

**Solution.**  
`recap_requests\*.json` are **local compact snapshots**. Chat copies. Upload fuel. They are not the provider prompt-cache billing object. Deleting yesterday’s snapshot does not delete your project and does not delete the live context Grok is using.

**How the code solves it.**  
`delete_old_recaps` only unlinks `session/recap_requests/*.json` older than the cutoff and older than a **30 minute** write grace. No recursion into `E:\`. No touch of `chat_history.jsonl` in that function.

---

### P12 — The brochure number vs the real uplink 📡

**Problem.**  
The phone speedtest is fat. The ISP page is fatter. You take 30% of the prettiest number and call it a cap. On this workstation the real upload is thinner, jumpy, and shared with everything else in the house. Your “45 Mbps governor” is above the pipe. Recaps still own the left lane. Chat still says retrying. You feel scammed by math.

**Solution.**  
The ceiling is a **fixed 4.5 Mbps**: 30% of a **conservative 15 Mbps** assume, not 30% of whatever bragged the loudest. Speed test on the widget is **display only**. It will not rewrite the QoS.

**How the code solves it.**  
Tray `Run-SpeedTest` runs official Ookla `speedtest.exe` if you drop it next to the scripts. It writes `last_down_mbps` / `last_up_mbps` into settings and says, in plain text, **“Recap cap stays 4.5 Mbps.”** `refresh-gcs-cap-from-speed.ps1` exists if you *want* a live 30% of this box. The installed morning/evening tasks do **not** call it. They re-apply the fixed 15 × 30% ceiling. Predictable beats a pretty number.

---

### P13 — “I’ll just block Google” 🚫

**Problem.**  
Resource Monitor shows `1e100.net` / Google / Cloudflare. You add a firewall rule with a flamethrower. Chat dies. You have invented a new problem.

**Solution.**  
Name the hosts. Chat = Cloudflare. Recaps = GCS. Throttle B. Leave A.

**How the code solves it.**  
Comments and prefix lists are the contract. If you add `104.18.0.0/16` to this script, you have forked the project into a foot-gun. Do not.

---

### P14 — Privacy off, still uploading 🔒

**Problem.**  
You set coding-data-retention opt-out. You still see uploads. You feel lied to.

**Solution.**  
There are **two** switches:

1. Product privacy / retention (Grok account / config).  
2. `[telemetry] trace_upload` plus the **GCS recap pipe**.

Pause in the tray flips (2) for **new** processes **and** slams QoS + firewall for the **current** process.

**How the code solves it.**  
`Set-RecapPaused $true`:

1. `set-grok-trace-upload.ps1 -Mode off` (TOML + user env)
2. Elevated `set-grok-gcs-cap.ps1 -Pause`

`Set-RecapPaused $false` turns telemetry back on and re-applies 4.5 Mbps (no firewall).

The button text flips to **Resume recap upload**. The tray menu does too.

Honest limit: Grok reads `trace_upload` at **process start**. We cannot hot-patch the running binary. That is why Pause is not “a boolean inside grok.exe.” It is a **network** stop.

---

### P15 — Ghosts in the registry 🪦

**Problem.**  
You want ghosts gone. You also have two real windows open. A reckless prune rewrites `active_sessions.json` while Grok is using it.

**Solution.**  
`--prune-ghosts` **no-ops** if any live `grok.exe` PID is still referenced. The tray only passes that flag when `Get-OpenChats` returns **zero** rows.

**How the code solves it.**  
`prune_ghost_registry()`: if `load_live_ids()` is non-empty, return `(0, live_count)`. Else rewrite the JSON via a temp file and `os.replace`.

---

### P16 — The Purge that went too far 💣

**Problem.**  
You clicked **Purge now** thinking it meant “the one chat I have in my head.” Hours was `0`. Skip was off. Five sessions. Hundreds of files. Two project pictures you still needed. Trust: gone.

**Solution.**  
- If a chat is **selected**: button reads **Purge selected**. Only that `session_id`.  
- If **no** selection: confirm dialog. Scope follows **Skip open chats**.  
- **Auto** never passes `--include-live`, even if Skip is unchecked.  
- `Busy` lock so a second click cannot stack a second Python.  
- Status line tells you, in English, what the next click will do.

**How the code solves it.**  
`Update-PurgeHint` + `Run-Purge`. `--only` sets `skip_live = False` for that one id but **still** refuses to rewrite JSONL if the session is live or locked (GIP-04). Files can still move. Recaps can still drop.

---

### P17 — “The symlink is 0 bytes. You deleted my art.” 🪞

**Problem.**  
Explorer, some agents, and your nervous system all read a reparse point as an empty file.

**Solution.**  
Open the sidecar. The bytes are there. `INDEX.csv` is the ledger. The tray **Open folder** button is not decoration.

**How the code solves it.**  
`SIDECAR = ~/.grok/image-sidecar`. Layout mirrors the session relative path. Blobs live under `blobs\`. Index columns: `utc,kind,source,sidecar`.

---

### P18 — Misc chat could not read last hour’s images 🧩

**Problem.**  
After a purge, an open (or recently open) agent tried the old path and failed. You did not want “archive.” You wanted “still works.”

**Solution.**  
Every `process_session` starts with `restore_links`. If the sidecar has a file and the session path does not, put the symlink back **before** doing any new moves.

**How the code solves it.**  
`restore_links` skips `INDEX.csv`, skips `blobs\` (those were never files in `assets/`), skips existing files and existing links.

---

### P19 — Dual PowerShell hosts 👥

**Problem.**  
Task Manager shows two `powershell.exe` running the tray. Two icons. Or one icon and a ghost host. Watchdog every 3 minutes keeps spawning STA children that die on the mutex, and you still *see* the flicker.

**Solution.**  
1. `ensure-grok-image-purge-tray.vbs` WMI-checks for an existing **`-File …grok-image-purge-tray.ps1`** host.  
2. The script itself checks the same **before** it relaunches as STA.  
3. Named mutex `Local\GrokImagePurgeTray` is the last gate.  
4. Desktop, Start Menu, Startup, `.cmd`, and the in-widget “Start with Windows” toggle **all** go through ensure. Not a raw `-File` shortcut that races the watchdog.

**How the code solves it.**  
Early versions matched *any* command line containing the script name. This agent’s own `pwsh -Command "…grok-image-purge-tray.ps1…"` looked like a tray. Ensure refused to start. The tray looked “gone.” Fix: require `-File`. That is a real bug we hit and closed.

---

### P20 — No icon in the tray 🫥

**Problem.**  
You launch from PowerShell 7 (`pwsh`). Apartment is MTA. WinForms `NotifyIcon` never appears. You think the program is vapor.

**Solution.**  
Detect Core **or** non-STA. Relaunch `C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -STA -WindowStyle Hidden`. VBS launchers already pass `-STA`.

**How the code solves it.**  
Top of `grok-image-purge-tray.ps1`. After the already-running checks, before any form.

---

### P21 — Pause that waits for a restart ⏸️

**Problem.**  
You click Pause. `trace_upload = false` is on disk. The **current** `grok.exe` never reread it. The truck keeps rolling.

**Solution.**  
Pause is a **network event**, not a config prayer.

**How the code solves it.**  
GIP-01: `-Pause` sets QoS to **0.8 Mbps** and plants `GrokGcsBlock_*` firewall rules. Resume tears those rules down and restores 4.5 Mbps. Status text says so. No more “45 Mbps” lie.

---

### P22 — Google moved storage to `192.178.x` 🌍

**Problem.**  
QoS only knew `34.*`, `35.*`, `104.154`, `142.250`, `172.217`. Live `Resolve-DnsName storage.googleapis.com` returned **`192.178.52.*` / `192.178.56.*`** plus `142.251.*`. Recaps walked around the cap in daylight.

**Solution.**  
Add `192.178.0.0/16`. Merge live `/32` and `/128`. Cache them. Re-apply twice a day.

**How the code solves it.**  
GIP-02 in `set-grok-gcs-cap.ps1`. After apply we measured **38 QoS policies**, `192.178.0.0/16` present, throttle **4,500,000**.

---

### P23 — Rewriting history under a live Grok ⚠️

**Problem.**  
You select the chat you are in and hit Purge. The Python starts rewriting `chat_history.jsonl` while Grok has it mapped. Welcome to a torn JSONL and a confused agent.

**Solution.**  
If the session id is live **or** `chat_history.jsonl.lock` exists: **do not rewrite** history or `updates.jsonl`. Still allowed: move old image **files** (with symlink) when you explicitly included live / selected that chat. Recap JSON unlinks are separate.

**How the code solves it.**  
GIP-04 in `process_session`. `rewrite_jsonl` also bails if `path + ".lock"` exists, as a second belt.

---

### P24 — Recaps never actually purged 🧪

**Problem.**  
The README (and the author, yesterday) said “purge images also purges recaps.” Dry-run on a real box: **`recaps=0`**. 410 MB of snapshots sat on disk. Every recap folder had a leftover `.lock`. GIP-04 treated lock as “touch nothing.”

**Solution.**  
Locks protect **history rewrite**. They do **not** veto recap unlinks. Closed chats with stale locks get their old recaps deleted on the same hours cutoff. Auto still skips **live** sessions for the image pass.

**How the code solves it.**  
GIP-07. Measured dry-run after the fix: hours=3 skip-live would delete **12 files / 61.7 MB** on closed chats. hours=0 include-live would delete **55 / 410.5 MB**. `--self-test` **PASS**.

---

### P25 — Auto / Skip / highlight: three different guns 🎛️

**Problem.**  
Humans assume “the row I clicked is what hourly Auto will hit.” They assume Purge now respects a highlight they forgot they cleared. They assume Skip unchecked means Auto will rewrite the live chat.

**Solution.**  
Write it on the widget. Repeat it here.

| Control | Images | History rewrite | Recaps (same hours) |
|---------|--------|-----------------|---------------------|
| **Auto every hour** | Closed chats only | Closed, unlocked only | Closed chats, same hours. Live recaps left to the 1 GB janitor |
| **Purge selected** | That session, even if live (files + symlink) | Never if live or lock | That session, same hours, 30 min grace |
| **Purge now** (nothing selected) | Confirm first. Skip on = closed only. Skip off = `--include-live` | Never if live or lock | Same scope as images |
| **1 GB janitor** | None | None | All sessions if total ≥ 1 GB |

**How the code solves it.**  
Tray argument builder. Status strings. This table.

---

### P26 — Watchdog false positive “already running” 🐕

**Problem.**  
You killed the tray to deploy a fix. Ensure looked at WMI, saw a `pwsh` whose **command line mentioned the script name**, and quit. No icon. You thought we shipped a brick.

**Solution.**  
Only a process whose command line contains **`-File`** and **`grok-image-purge-tray.ps1`** counts as the tray.

**How the code solves it.**  
VBS nested `InStr` checks. PowerShell `-like '*-File *grok-image-purge-tray.ps1*'`.

---

### P27 — Live chats grow recaps like weeds 🌱

**Problem.**  
The chats that generate recaps are the chats you **leave open**. Auto refuses to touch them. Without a size valve, Grids (or website-tests, or you-name-it) will quietly rebuild the 11 GB truck.

**Solution.**  
A janitor with **no extra button**. If all `recap_requests` together pass **1 GB**, delete snapshots older than **3 hours**, then oldest-first, until under 1 GB. Never delete a file newer than **30 minutes**.

**How the code solves it.**  
`janitor_recaps`. Runs at the end of every Python invocation (unless `--keep-recaps`). Tray starts a one-shot at ~12 seconds, then hourly, even if Auto is off. Log line:

```
RECAP_JANITOR triggered=0  files=0 (0.0 MB)  remain=410.5 MB  cap=1.0 GB
```

That line is real. We ran it. Under the cap, it did nothing. Correct.

---

### P28 — The 45 Mbps typo that would have ruined trust 🏷️

**Problem.**  
An early Resume balloon said “45 Mbps” (30% of 150). The actual policy was 4.5. You would have believed the balloon and wondered why Chrome still felt fine and the cap “did nothing.”

**Solution.**  
Every user-facing string says **4.5**. Pause says **firewall + 0.8 Mbps**.

**How the code solves it.**  
`Set-RecapPaused` status and balloons. `Update-RecapButton` also flips the context-menu text.

---

### P29 — Reboot, crash, gone 🔄

**Problem.**  
A tray that is not there after breakfast is a tray you will uninstall in your head.

**Solution.**  
Three belts:

1. Startup folder shortcut **Grok Image Purge.lnk** → ensure VBS  
2. Task **GrokImagePurgeLogon** at sign-in  
3. Task **GrokImagePurgeWatchdog** every **3 minutes**

**How the code solves it.**  
`install-grok-image-purge-autostart.ps1`. The widget checkbox **Start with Windows** writes the **same** ensure shortcut, not a raw PowerShell line.

---

### P30 — “I ran a speed test, why did the cap move?” 🏎️

**Problem.**  
You want to *see* what this box can do. You do **not** want a lucky speedtest to raise the recap ceiling and hand the uplink back to the truck. Those two jobs fight unless the test is display-only.

**Solution.**  
The test never calls `set-grok-gcs-cap.ps1`.

**How the code solves it.**  
`Run-SpeedTest` only updates settings + status. `refresh-gcs-cap-from-speed.ps1` is optional, not scheduled.

---

## 🎁 What you get (the stack)

Let’s talk about the investment. It is free. MIT. The stack is the point.

| Piece | What it is worth in the real night |
|-------|-------------------------------------|
| Tray widget | Hours, list, Purge, Auto, Skip, Pause, Speed, Open folder |
| Python surgeon | Files, blobs, recaps, ghosts, dry-run, self-test |
| Sidecar + INDEX.csv | Your pictures still exist. You can open them. |
| Symlink restore | Open chats do not go blind |
| GCS QoS 4.5 Mbps | Recaps stop eating the uplink |
| Pause firewall | Current job stops **now** |
| DNS + IP cache | Cap survives Google moving to `192.178` |
| 9am / 9pm refresh | Drift does not get a 12-hour head start |
| 3 minute watchdog | Crash is a 180 second problem, not a lost week |
| 1 GB recap janitor | The truck cannot become 11 GB again without a fight |
| Single-instance mutex | One icon. One host. |
| `--self-test` | You can prove the recap rules without touching your sessions |

An offer you’d feel stupid refusing, if the alternative is **retrying**.

---

## 🧪 How a purge actually works

One session. One pass. In order. This is the law inside `process_session`.

```
1. If Auto/skip-live AND this id is a live grok.exe PID
      → skip the whole session. Count it. Leave.
2. restore_links() from sidecar (repair missing pointers)
3. collect_image_files() by mtime vs hours cutoff
      skip existing symlinks (already archived)
      only .png .jpg .jpeg .webp .gif .bmp
      only assets/ and images/
4. move_files() to sidecar + symlink back + INDEX.csv
5. If live PID or chat_history.jsonl.lock
      → do NOT rewrite JSONL
   Else
      → rewrite_jsonl(chat_history.jsonl)
      → optionally updates.jsonl (tray passes --skip-updates)
6. If purge_recaps (default on)
      → delete recap_requests/*.json older than cutoff
        AND older than 30 minutes
7. After ALL sessions: janitor_recaps if total ≥ 1 GB
```

**hours = 0** means cutoff is “now.” Combined with the 30 minute grace, that means “everything except files Grok may still be writing.”

**Dry-run** prints the same report and writes nothing.

---

## 🖥️ The tray, button by button

Dark fixed tool window. Sits near the tray. Does not steal the taskbar. Left-click the icon to open. Right-click for the menu.

| Control | What it does | What it does **not** do |
|---------|--------------|-------------------------|
| **Older than (hours)** `0–168` | Cutoff for images **and** matching recaps | Does not change the 1 GB janitor’s 3 hour preference |
| **Open chats list** | Live `grok.exe` only. Title from `summary.json` if present | Ghosts are not listed. Ghost **count** is in the status line |
| **Auto every hour** | Closed chats. Your hours. No live rewrite | Does not honor the highlight. Does not include live. |
| **Skip open chats** | Manual Purge now without a selection | Ignored by Auto (Auto always skips live). Ignored by Purge selected (`--only`) |
| **Purge now / Purge selected / Clear leftovers** | Label changes with selection / empty list | Will confirm if you are about to hit everything |
| **Clear selection** | Unhighlight so you can Purge now globally | Not a purge |
| **Open folder** | `~\.grok\image-sidecar` | Not the session folder |
| **Speed test** | Ookla, if `speedtest.exe` sits beside the scripts | Does not change QoS |
| **Pause recap upload** | Telemetry off + GCS firewall + 0.8 Mbps | Does not pause **chat**. Does not need a Grok restart for the network stop |
| **Resume recap upload** | Telemetry on + 4.5 Mbps, firewall gone | Does not “uncap” Cloudflare (it was never capped) |
| **Start with Windows** | Ensure-VBS shortcut in Startup | Does not install the QoS tasks (those need admin once) |
| **Tray → Exit** | Stops timers, hides icon | Watchdog may start it again within 3 minutes. That is the point. |

Settings persist in `purge-tray-settings.json` next to the script (not committed):

```json
{
  "hours": 3,
  "auto": false,
  "skip_live": true,
  "recap_paused": false,
  "last_up_mbps": 0,
  "last_down_mbps": 0,
  "last_run": "",
  "last_result": ""
}
```

---

## 👻 Behind the scenes (no button)

You asked if we tested the things you cannot see. Yes.

| Hidden job | When | Proof |
|------------|------|-------|
| Recap delete on image purge | Every Python run unless `--keep-recaps` | Dry-run after GIP-07 showed 12 / 61.7 MB at 3h |
| 1 GB janitor | End of every Python run + tray +12s + hourly | Log: `RECAP_JANITOR triggered=0 remain=410.5 MB` |
| Restore missing symlinks | Start of every session pass | `restore_links` |
| Ghost prune | Only if open-chat list is empty | `--prune-ghosts` |
| DNS refresh of GCS | Every cap apply, 9:00, 21:00 | `gcs-ip-cache.txt` (local, gitignored) |
| Single-instance | Every launch | Mutex + WMI |
| Watchdog | Every 3 minutes | Task Scheduler |
| Self-test | `python archive-session-images.py --self-test` | Prints `SELFTEST PASS` |

If a hidden job is not in this table, it does not exist. We do not have a secret third pipe.

---

## 📦 File map

```
Grok-Image-Purge/
├── README.md                          ← you are here
├── LICENSE                            ← MIT
├── .gitignore                         ← logs, settings, Ookla binary, IP cache
└── scripts/
    ├── archive-session-images.py      ← the surgeon
    ├── archive-session-images.cmd     ← double-click helper
    ├── grok-image-purge-tray.ps1      ← the widget
    ├── grok-image-purge-tray.cmd      ← starts via ensure VBS
    ├── ensure-grok-image-purge-tray.vbs
    ├── start-grok-image-purge-tray.vbs
    ├── install-grok-image-purge-autostart.ps1
    ├── set-grok-gcs-cap.ps1           ← Pipe B governor (USE THIS)
    ├── set-grok-trace-upload.ps1      ← telemetry key only
    ├── set-grok-upload-cap.ps1        ← caps ALL of grok.exe (DON'T default)
    └── refresh-gcs-cap-from-speed.ps1 ← optional live 30% (NOT scheduled)
```

**Runtime (created on your machine, never in git):**

| Path | Role |
|------|------|
| `~\.grok\scripts\` | Where we recommend you run from |
| `~\.grok\image-sidecar\` | Archived pictures + `INDEX.csv` |
| `~\.grok\sessions\` | Grok’s own session store (read/repair/trim) |
| `~\.grok\active_sessions.json` | Open/ghost registry |
| `~\.grok\config.toml` | Only `trace_upload` is flipped by Pause |
| `~\.grok\scripts\purge-tray-settings.json` | Widget memory |
| `~\.grok\scripts\purge-tray.log` | Start / already-running / janitor lines |
| `~\.grok\scripts\gcs-ip-cache.txt` | Last live storage IPs |

---

## 📥 Install on Windows

You need:

- Windows 10/11
- Windows PowerShell 5.1 (already there)
- Python 3.10+ on `PATH` as `python`
- Permission to create QoS policies and (for Pause) firewall rules: **Run as administrator** once per cap apply
- Optional: [Ookla Speedtest CLI](https://www.speedtest.net/apps/cli) saved as `speedtest.exe` next to the scripts

### 1. Get the code

```powershell
git clone https://github.com/RatioArtificiosa/Grok-Image-Purge.git
cd Grok-Image-Purge
```

### 2. Install into Grok’s script home

```powershell
$dest = Join-Path $env:USERPROFILE '.grok\scripts'
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Copy-Item -Force .\scripts\* $dest
```

### 3. Tray + watchdog

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.grok\scripts\install-grok-image-purge-autostart.ps1"
```

That creates the Startup shortcut, `GrokImagePurgeLogon`, `GrokImagePurgeWatchdog`, and starts the widget if it is down.

Pin it yourself if you want. Desktop and Start Menu shortcuts should target:

```
wscript.exe //nologo "%USERPROFILE%\.grok\scripts\ensure-grok-image-purge-tray.vbs"
```

Name them **Grok Image Purge**. The live box that birthed this repo has that exact shortcut on Desktop, under Start → Programs, and in the Startup folder. All three call **ensure**, never a raw `-File` line.

The open-chat list refreshes every **15 seconds** while the window is visible. You do not need to close and reopen it to see a window you just launched.

### 4. Recap cap at 4.5 Mbps (admin)

```powershell
Start-Process powershell -Verb RunAs -ArgumentList @(
  '-NoProfile','-ExecutionPolicy','Bypass','-File',
  "$env:USERPROFILE\.grok\scripts\set-grok-gcs-cap.ps1",
  '-LinkMbps','15','-Percent','30'
)
```

Schedule the same command at **09:00** and **21:00** if you want the twice-daily refresh (Task Scheduler, highest privileges).

### 5. Prove the surgeon

```powershell
python "$env:USERPROFILE\.grok\scripts\archive-session-images.py" --self-test
python "$env:USERPROFILE\.grok\scripts\archive-session-images.py" --hours 3 --skip-updates --dry-run
```

You want `SELFTEST PASS` and a dry-run `TOTAL` line. If `recaps=0` and you know you have recap folders, you are probably only looking at **live** sessions (Auto will skip them) or everything is newer than your hours.

---

## ⌨️ CLI reference

```text
python archive-session-images.py [options]
```

| Flag | Default | Meaning |
|------|---------|---------|
| `--hours N` | `3` | Archive images (and matching recaps) with `mtime` older than N hours. `0` = everything except the 30 min recap grace |
| `--dry-run` | off | Print. Write nothing |
| `--only SESSION_ID` | off | One folder. Implies “include this even if live” for **file move**. Still no JSONL rewrite if live/lock |
| `--include-live` | off | Do not skip live sessions for file move / recap delete |
| `--skip-updates` | off | Do not rewrite `updates.jsonl` (the tray always passes this) |
| `--keep-recaps` | off | Leave `recap_requests` alone and skip the janitor |
| `--prune-ghosts` | off | Clean `active_sessions.json` only if no live grok chat |
| `--recap-max-gb N` | `1.0` | Janitor trigger |
| `--recap-hours N` | `3.0` | Janitor prefers files older than this |
| `--recap-janitor-only` | off | Skip images/history. Only the size valve |
| `--self-test` | off | Temp-dir unit path. Exit 0/1 |

`GROK_HOME` env overrides `~\.grok` (used by the self-test).

**QoS:**

```powershell
.\set-grok-gcs-cap.ps1 -LinkMbps 15 -Percent 30          # 4.5 Mbps
.\set-grok-gcs-cap.ps1 -Pause                            # firewall + 0.8 Mbps
.\set-grok-trace-upload.ps1 -Mode off                    # Pause half
.\set-grok-trace-upload.ps1 -Mode on                     # Resume half
```

Remove the cap:

```powershell
Get-NetQosPolicy | Where-Object { $_.Name -like 'GrokGcsCap_*' } |
  ForEach-Object { Remove-NetQosPolicy -Name $_.Name -Confirm:$false }
Get-NetFirewallRule | Where-Object { $_.DisplayName -like 'GrokGcsBlock*' } |
  ForEach-Object { Remove-NetFirewallRule -Name $_.Name -Confirm:$false }
```

---

## ⏰ Scheduled tasks and autostart

| Task / item | When | What |
|-------------|------|------|
| Startup `\Grok Image Purge.lnk` | Logon | ensure VBS |
| `GrokImagePurgeLogon` | Logon | ensure VBS |
| `GrokImagePurgeWatchdog` | Every 3 min | ensure VBS |
| `GrokGcsCapMorning` | 09:00 daily | `set-grok-gcs-cap.ps1 -LinkMbps 15 -Percent 30` |
| `GrokGcsCapEvening` | 21:00 daily | same |

Note: those QoS tasks were created with “no start on batteries” on the box that birthed this repo. A desktop on wall power is fine. A laptop on battery will skip until AC. Change the task if that is you.

---

## 🛡️ Safety contract

Read this twice. This is the Power Guarantee of a tool that sits next to your live agent.

1. **Never** edits files on `E:\` or any project cwd. Session store only.  
2. **Never** deletes an image. Move + symlink, or copy fallback.  
3. **Never** rewrites `chat_history.jsonl` for a live PID or a present `.lock`.  
4. **Never** firewalls Cloudflare chat ranges.  
5. **Never** prunes `active_sessions.json` while any listed chat is still a live `grok.exe`.  
6. **Never** deletes a recap newer than 30 minutes.  
7. **Never** lets Auto pass `--include-live`.  
8. **Never** stacks two Purges (`Busy`).  
9. **Never** commits your settings, logs, IP cache, or Ookla binary.  
10. **Never** claims recaps are a billing cache. They are files. We treat them as files.

If a future change breaks one of these ten, it is a bug. Open an issue. Name the number.

---

## 🥊 FAQ / objection crush

**“Too scary. I will just close Grok.”**  
Closing Grok does not empty `recap_requests` or the GCS queue from the last run. The truck can still be in the driveway. Purge closed chats. Cap the pipe. Then close windows if you want.

**“I need those screenshots in the chat.”**  
They are in the sidecar. The path still works via symlink. The JSONL pointer says `[image archived]` plus the full path. You did not throw art in a shredder. You moved the piano out of the hallway.

**“Won’t this break compaction / memory?”**  
Compaction reads what Grok already summarized. Removing **old pixels from disk and from closed JSONL** reduces the next recap payload and the next accidental re-inject. It does not wipe the model’s current working summary.

**“Why not cap all of grok.exe?”**  
Because chat and recap share a process and **do not** share a destination. Process QoS would make the conversation stutter. Destination QoS makes the **upload** stutter. That is the whole trick.

**“Why 4.5 and not 30% of whatever I speedtest?”**  
Because the number on the speedtest is a liar in a nice suit.

Phone on Wi-Fi. Laptop on the same router. ISP brochure in another tab. Three different uploads. You grab the fattest one, take 30%, and congratulate yourself.

Then this workstation still has a thin, jumpy, shared uplink. Your “cap” is higher than the pipe. Recaps still own the left lane. Chat still says retrying.

A fixed **4.5 Mbps** ceiling (30% of a conservative **15 Mbps** assume) leaves room for the conversation. Predictable beats clever.

The optional refresh script is there if you want a live 30% of *this* box. The default machine will not chase a pretty number.

**“Pause did not flip the running Grok’s config.”**  
Correct. Config is for the **next** window. Pause is for the **network right now**. If uploads continue after Pause, you added a new GCS prefix we do not know yet. Run `Resolve-DnsName storage.googleapis.com` and open an issue with the IPs.

**“Explorer says 0 bytes.”**  
Reparse point. Open the sidecar.

**“The tray vanished.”**  
Wait 3 minutes (watchdog) or run the ensure VBS. If a script or agent has `-File grok-image-purge-tray.ps1` already running, ensure will refuse a second host. That is P19 working.

**“Can I run this on macOS / Linux?”**  
The Python surgeon is mostly portable (`GROK_HOME`, `os.kill` fallback). The tray, QoS, firewall, VBS, and Task Scheduler are **Windows**. This war was a Windows war.

**“Will you edit Grok itself?”**  
No. We do not ship exploits, we do not patch `grok.exe`, we do not inject into the TUI. Sidecar + OS policy. That is the fence.

---

## 🔧 Troubleshooting

| You see | Check |
|---------|--------|
| No tray icon | Are you on `pwsh`? Use the VBS / `-STA` 5.1 host. Look at `purge-tray.log`. |
| Two icons | Kill extra `powershell.exe -File …tray.ps1`. Mutex should prevent the next spawn. |
| Purge did nothing | Dry-run. Live skip? Hours too high? Already symlinks? |
| Recaps still 400 MB | Under 1 GB janitor cap. Live session Auto will not touch. Purge selected, or wait for 1 GB, or `--include-live`. |
| Chat retrying after Pause | You may have blocked Cloudflare by hand. Remove any rule that mentions `104.18` / `2606:4700`. |
| QoS has no `192.178` | Re-run `set-grok-gcs-cap.ps1` as admin. Google moved. |
| `SELFTEST FAIL` | Python cannot write temp files, or a clock/DST edge. Open an issue with the printed names. |
| UAC every Pause | Expected. QoS and firewall are machine policy. |
| Speed test missing | Place official `speedtest.exe` in the scripts folder. Accept license on first run. |

---

## 🧠 Tokens, PDFs, video, and what still costs you

Look, let’s be brutally honest about media.

This tool archives **raster images** in session folders and **base64 image payloads** in JSONL.

| You dropped | What Grok does | What this tool does |
|-------------|----------------|---------------------|
| PNG / JPG / WEBP / GIF / BMP in `assets/` or `images/` | Path gets referenced. File can be re-read. Recap copy can include it. | After N hours: move to sidecar, symlink back |
| `data:image/...;base64` in history | The line **is** the image. Compaction does not delete the line. | Extract to `blobs/`, replace with a pointer (closed / unlocked history only) |
| PDF as **screenshots** (40 pages × 40 PNGs) | Those are images. They behave like images. Thirty compacts later the **files** can still exist. | Same as any image. Hours cutoff. |
| Actual `.pdf` / `.mp4` / `.docx` in the **project** | Tool-read cost if the agent opens them. Not a session `assets/` image. | **Does not touch them.** Out of scope. |
| Imagine / `image_gen` outputs saved into the session | Same as any session PNG | Archived like any session PNG |

If you paste 40 PDF page-shots, you did not “send a PDF.” You sent **40 pictures**. Compaction will summarize the *conversation*. It will not invent a law of physics that deletes those 40 files from `sessions\...\images`.

That is why the first mistaken **Purge now** (hours `0`, Skip off, nothing selected) moved **285 files and 66 blobs** before we locked the button to selection + confirm. The machine works. The safety rails had to catch up to human hands. They did.

---

## 🧬 The three layers of memory

People mash these together. Then they make the wrong cut.

```
LAYER 1  Live context
         What this grok.exe is holding right now.
         contextTokensUsed  (example we saw: 212,255 / 500,000)

LAYER 2  Disk history
         chat_history.jsonl  +  assets/  +  images/
         Survives compact. Survives restart. This is what we archive.

LAYER 3  Recap / upload
         recap_requests/*.json  +  gcsQueuePendingBytes
         Example we saw: 11.4 GB pending. Separate from Layer 1.
```

Compaction moves Layer 1 toward a summary.  
Purge moves Layer 2 pixels into the sidecar.  
Janitor + QoS + Pause attack Layer 3.

If you only compact, Layer 2 and Layer 3 keep eating the uplink.  
If you only cap QoS, Layer 2 keeps refilling Layer 3.  
If you only delete recaps, Layer 2 still has the museum.

You need the **machine**. Not one lever.

---

## 🩹 Engineering scars (so you do not repeat them)

These are not theory. These are the cuts we took while building the widget on Windows PowerShell 5.1.

| Scar | What happened | The rule we shipped |
|------|----------------|---------------------|
| `ArgumentList.Add($null)` | PS 5.1 threw. No tray. | Build `-Arguments` as **one string**. |
| Unicode em dash in labels | Parser / file encoding ate the script. | ASCII labels only in the tray (`Pause recap upload`). |
| `pwsh` + MTA | `NotifyIcon` never appeared. | Force `WindowsPowerShell\v1.0\powershell.exe -STA`. |
| STA relaunch without a probe | Watchdog spawned a second host every 3 minutes. | Process check + mutex **before** spawn. |
| Process check too greedy | Any `pwsh -Command` that *mentioned* the script looked like the tray. Ensure refused to start. | Require `-File` in the command line. |
| `9748` matching `19748` | Naive substring PID check. | Regex token boundary + `grok.exe` name. |
| Stale `.lock` files by the hundred | Grok leaves `chat_history.jsonl.lock` after close. Recap delete returned 0. | Lock blocks **JSONL rewrite** only. |
| `142.250` + `172.217` on **firewall** | Would have kneecapped Chrome Google. | Firewall Pause uses storage-ish + live `/32` only. QoS may still include the wider Google ranges. |
| `www.googleapis.com` as a DNS source | Resolves to `172.217` / `2001:4860`. That is general Google API, not GCS. | We resolve **storage.googleapis.com** and **storage.l.googleusercontent.com** only. |
| Resume balloon said 45 Mbps | 30% of the **wrong** number (download, phone, brochure). | Every string says **4.5 Mbps**. |
| Auto + hours 0 + Skip off | Would have been a hourly museum-wipe of **open** chats. | Auto **never** `--include-live`. |
| Full Purge, no selection | 285 files / 66 blobs before the human finished the sentence. | Confirm dialog. Selection-first labels. |
| Plugins: Cloudflare, Figma, Sentry, Stripe | OAuth retry storm next to a healthy model. | Remove what you do not need. Keep DevTools if you use the browser. This repo still does not edit MCP creds. |

If you fork this and “clean up” any of those rules because they look ugly: you will meet the scar again.

---

## ✅ Verify it is actually working

Do not trust a screenshot of the widget. Trust commands.

**One tray host:**

```powershell
Get-CimInstance Win32_Process | Where-Object {
  $_.Name -eq 'powershell.exe' -and
  $_.CommandLine -like '*-File *grok-image-purge-tray.ps1*'
} | Select-Object ProcessId, CommandLine
```

You want **one** row.

**QoS is 4.5 Mbps and includes `192.178`:**

```powershell
Get-NetQosPolicy | Where-Object { $_.Name -like 'GrokGcsCap_*' } |
  Select-Object Name, ThrottleRate, IPDstPrefix |
  Format-Table -AutoSize
```

Look for `ThrottleRate = 4500000` and a `192.178.0.0/16` row after a modern apply.

**Pause planted firewall (only while paused):**

```powershell
Get-NetFirewallRule | Where-Object { $_.DisplayName -like 'GrokGcsBlock*' }
```

Resume must return **zero** rows.

**Surgeon + recap path:**

```powershell
python $env:USERPROFILE\.grok\scripts\archive-session-images.py --self-test
python $env:USERPROFILE\.grok\scripts\archive-session-images.py --hours 3 --skip-updates --dry-run
```

`SELFTEST PASS`. Dry-run `RECAP_JANITOR` line. `remain=` should match what you measure on disk.

**Sidecar is real bytes:**

```powershell
Get-ChildItem $env:USERPROFILE\.grok\image-sidecar -Recurse -File |
  Measure-Object -Property Length -Sum
```

Explorer’s 0-byte symlink is not this number. This number is the art.

**Live PIDs vs ghosts:**

```powershell
Get-Content $env:USERPROFILE\.grok\active_sessions.json
Get-Process grok -ErrorAction SilentlyContinue | Format-Table Id, ProcessName
```

If JSON has five rows and `Get-Process` has two, you have ghosts. The tray list should show two.

---

## 🔎 Search terms (if you Googled here)

If you arrived with any of these in the box, you are in the right repo.

`grok build retrying` · `grok tui reconnecting` · `gcsQueuePendingBytes` · `storage.googleapis.com grok upload` · `recap_requests grok` · `chat_history.jsonl data:image` · `grok session images huge` · `active_sessions.json ghost` · `grok.exe too many processes` · `starlink grok slow upload` · `cloudflare 104.18 grok` · `trace_upload config.toml` · `coding_data_retention_opt_out still uploading` · `grok compaction still slow` · `windows qos grok` · `powershell notifyicon not showing sta` · `grok mcp oauth cloudflare figma sentry` · `symlink 0 bytes windows explorer` · `purge session images keep them`

---

## 🚫 What we will never do

- Touch your product tree.  
- Delete pictures instead of archiving them.  
- Block the chat edge to “save bandwidth.”  
- Pretend recaps are a paid cache.  
- Auto-rewrite an open `chat_history.jsonl`.  
- Clear ghosts while a listed window is still alive.  
- Change the 4.5 Mbps ceiling because a speed test felt exciting.  
- Ship `speedtest.exe`, your logs, or your session ids.

The clock is ticking on any box that still has an 11 GB GCS queue and a thin uplink.

Two choices.

Keep praying the next retry is the last one.

Or install the machine, dry-run it, and take the pictures out of the hallway.

---

## 📄 License

MIT. See [LICENSE](LICENSE).

Grok, grok.exe, and xAI are trademarks of their owners. This is an unofficial sidecar. Ookla Speedtest is optional and not bundled.

---

<p align="center">
  <sub>Built on a Windows box that was tired of retrying. Shipped so the next person does not have to spend a night in Resource Monitor.</sub>
</p>
