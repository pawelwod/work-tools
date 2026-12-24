# vastai

A toolkit for renting GPU instances on demand from [Vast.ai](https://vast.ai)
and running LLM inference servers (llama.cpp) on them, with automatic
cost-saving safeguards.

## How it works

1. `vast-search-offers.py` searches the Vast.ai marketplace for GPU offers
   matching a model config file (or a raw query), filtering by transfer price,
   blacklisted machines, and prioritizing "liked" hosts. Prints up to 5
   accepted offer IDs.
2. `vast-up.sh <model.conf>` creates an instance from the best offer, starts
   `llama-server` in a llama.cpp CUDA Docker image, uploads a watchdog, sets
   up an SSH tunnel, and waits until the model responds.
3. `vast-down.sh` tears the instance down and archives its config to
   `instances/destroyed/`.

## Layout

| File | Purpose |
| --- | --- |
| `vast-search-offers.py` | Offer search/filtering (needs `vastai` SDK + API key) |
| `vast-up.sh` | Rent an instance, start the model server, open the tunnel |
| `vast-down.sh` | Destroy an instance and archive its config |
| `instance.sh` | Shared library: instance selection, SSH helpers, tunnel, retries |
| `watchdog.sh` | Runs on the remote machine; self-destructs the instance when the SSH tunnel has been idle for N minutes |
| `llama-restart.sh` | Restart `llama-server` on a running instance |
| `vast-info.sh` | Print connection details (API URL, model, tunnel status) |
| `ssh.sh` / `ssh_tunel.sh` | SSH access and tunnel control |
| `instance-push.sh` / `instance-pull.sh` | File transfer helpers |
| `vast-like.sh` / `like-list.txt` | Manage preferred machine IDs |
| `vast-blacklist.sh` / `vast-blacklist.txt` | Manage blacklisted machine IDs |
| `models/*.conf` | Per-model configs (see `models/model.conf.schema`) |

## FIXME

Known bugs and issues, ordered roughly by severity.

### High severity (functional bugs)

- [x] `vast-up.sh` — `--no-liked` used to pass a bogus empty argument to
  `vast-search-offers.py` (`LIKED=""` expanded to one empty positional
  argument). **Fixed** via `unset LIKED` and `${LIKED[@]:-}`.
- [ ] `vast-down.sh` ignores the instance id it is given. `instance.sh`'s
  `parse_args` puts `"$INST"` into `CMD_ARGS`, not into `INST`, so
  `select_instance` falls back to listing `instances/active/` — picking the
  only one or prompting interactively. The `trap` in `vast-up.sh` calls
  `./vast-down.sh "$INST"` (no `-i`), so with multiple active instances it
  can prompt for / destroy the **wrong** instance. Fix: pass `-i "$INST"`
  (or export `INST` before sourcing `instance.sh`).
- [x] `instance-pull.sh` / `instance-push.sh` reject valid single-argument
  usage: the check `[[ "${#CMD_ARGS[@]}" -lt 2 ]]` requires 2 args, but the
  destination is optional (`pull_file`/`push_file` have defaults). Should be
  `-lt 1`. **done**
- [ ] `vast-blacklist.sh` can blacklist the literal string `"null"`: unlike
  `vast-like.sh`, its jq has no `select(.machine_id != null)` guard. It also
  uses `grep -qx` (regex) while `vast-like.sh` uses `grep -Fqx` (fixed) —
  inconsistent.
- [x] `vast-search-offers.py` — `load_blacklist` doesn't strip whitespace
  (unlike `load_liked_hosts`), so a blacklist file with trailing spaces or
  CRLF line endings will never match `str(machine_id)`, silently disabling
  the blacklist. **load_machine_ids function**

### Medium severity
- [ ] models: add '--no-mmproj' flag
- [ ] `vast-search-offers.py` — `transfer_cost_per_tb` does
  `float(offer.get(field) or 0)`, so an offer with no
  `inet_down_cost`/`inet_up_cost` gets cost `0` and **passes** the
  `--max-tb-price` filter. Unknown cost should arguably reject the offer.
- [ ] `vast-search-offers.py` — `has_nvlink` returns on the first non-None
  field; if `bw_nvlink` exists but is `0` while another field (e.g.
  `gpu_nvlink`) has a positive value, it returns `False` early and never
  checks the others.
- [ ] `watchdog.sh` — silent failure → cost leak: it starts with
  `: "${CONTAINER_ID:?}" "${CONTAINER_API_KEY:?}"`. If Vast.ai doesn't inject
  those env vars into the onstart environment, the watchdog exits immediately
  and the auto-destroy never happens — a forgotten instance keeps billing.
  Verify these vars actually exist on a Vast.ai instance.
- [x] Config copy-paste error: `models/qwen3-coder-30B-q4_k_m.conf` sets
  `HF_MODEL="unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M"` — the filename says
  Qwen3-Coder-30B but the model is Qwen4-35B.
- [X] `MIN_VRAM` units — verify GB vs MB: the schema says "Minimum VRAM in
  GB" and the query builds `gpu_ram>={min_vram}` (e.g. `>=32`). Vast.ai's
  `gpu_ram` field is typically in **MB** (e.g. 32768). If so, `gpu_ram>=32`
  matches nearly every GPU and the VRAM filter is effectively a no-op.
- [ ] `vast-up.sh` — `realpath` runs before `cd`: `LIKED` and `BL` are
  `realpath`'d before `cd "$(dirname "$0")"`. If `VAST_LIKE_LIST` /
  `VAST_BLACKLIST` are relative paths, they resolve against the **caller's**
  cwd, not the script's directory.
- [ ] `vast-down.sh` — relative paths for archive: `mkdir -p
  instances/destroyed` and `mv "$D" instances/destroyed/` use paths relative
  to cwd, not `$ROOT`. Running it from outside the `vastai/` dir archives to
  the wrong place.

### Low severity / security

- [x] Model server exposed to the network: `manage_ssh_tunnel up` binds
  `-L "0.0.0.0:$PORT:..."` and the server runs **without an API key**. Anyone
  reachable on the network can use the rented GPU. Consider binding
  `127.0.0.1:$PORT` instead. - **by desing**
- [ ] API key visible in process env: `watchdog.sh` passes
  `$CONTAINER_API_KEY` via `-H "Authorization: Bearer ..."`; it is readable
  from `/proc/<pid>/environ`. - **Fix by dynamic API key creation and invocation. Explore creation options.** 
- [X] Dead code: `vast-up.sh` used to export `LOG_ACTIVE=1` "for
  vast-down.sh", but nothing ever reads it.
- [ ] `vast-search-offers.py` — `print(offer_id)` can print `None` if an
  offer lacks an id; `int(model_settings.get("NUM_GPUS", "1"))` raises an
  uncaught `ValueError` on a non-numeric value.
- [x] Cosmetic: filename typo `ssh_tunel.sh` (vs "tunnel").