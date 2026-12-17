#!/usr/bin/env bash
# Flutter custom-device runDebug hook.
# Args: $1 = appName (pubspec name), $2 = Flutter engineOptions string.
# Launches the installed Runner app with x86sim and streams console output.
# Flutter's iOS engine prints the Dart VM service URL through NSLog/os_log
# rather than stdout, so x86sim's --console never sees it. Poll the new
# process's os_log and echo the URL in the format Flutter's custom-device log
# reader expects. Stop the app on SIGTERM.
set -u
source "$(dirname "$0")/common.sh"

require_device || exit 1
project_dir="$(project_root)" || exit 1
app="$(app_path_for_project "$project_dir")"
bundle_id="$(bundle_id_from_app "$app" || true)"
if [ -z "$bundle_id" ]; then
  log "Cannot determine bundle id from $app/Info.plist"
  exit 1
fi

engine_options="${2:-}"
engine_args=()
if [ -n "$engine_options" ]; then
  # Flutter emits a space-separated option string. Values here do not contain
  # quoted whitespace for the normal run/debug configuration.
  read -r -a engine_args <<<"$engine_options"
fi

run_dir="$STATE_DIR/run-$$"
mkdir -p "$run_dir"
console_log="$run_dir/console.log"
: >"$console_log"
# Keep adapter diagnostics on disk: the Flutter tool does not surface the
# hook's stderr, and this is the only record when a debug session misbehaves.
exec 2>>"$run_dir/err.log"

launch_pid=""
tailer_pid=""
vmfind_pid=""
watchdog_pid=""
app_pid=""
cleaned_up=0

terminate_app() {
  timeout 15 "$X86SIM_APPIMAGE" x86sim --phone "$DEVICE" terminate "$bundle_id" >/dev/null 2>&1 || true
}

# Guest pid of the running Runner for this bundle (from `x86sim ps`), or empty.
guest_runner_pid() {
  timeout -k 2 15 "$X86SIM_APPIMAGE" x86sim --phone "$DEVICE" ps 2>/dev/null \
    | awk -v b="$bundle_id" '$0 ~ b { print $1; exit }'
}

# Resolve the installed bundle's host-side Runner path. The guest PID in
# os_log is not a host PID; the host Runner process is a normal Linux process
# whose command line contains this path, so liveness can be checked locally
# (fast) instead of spawning `x86sim ps` (slow, and it can time out while the
# simulator is busy translating the app).
device_data="${X86SIM_DEVICE_DATA:-$HOME/.local/share/x86sim/var/device-a64-$DEVICE/data}"
runner_rel="$(python3 - "$device_data/Containers/Bundle/Application" "$bundle_id" <<'PY'
import glob, os, plistlib, sys
base, wanted = sys.argv[1], sys.argv[2]
for plist in sorted(glob.glob(os.path.join(base, "*", "Runner.app", "Info.plist")),
                    key=os.path.getmtime, reverse=True):
    try:
        info = plistlib.load(open(plist, "rb"))
    except Exception:
        continue
    if info.get("CFBundleIdentifier") == wanted:
        app = os.path.dirname(plist)
        parts = app.split("/data/", 1)
        if len(parts) == 2:
            print("data/" + parts[1] + "/Runner")
        break
PY
)"

host_runner_pid() {
  [ -n "$runner_rel" ] || return 0
  local p cmd
  for p in $(pgrep -f -- "$runner_rel" 2>/dev/null); do
    cmd="$(tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null)"
    case "$cmd" in
      *"/$runner_rel"*) printf '%s\n' "$p"; return 0 ;;
    esac
  done
  return 0
}

guest_app_alive() {
  if [ -n "$runner_rel" ]; then
    [ -n "$(host_runner_pid)" ]
    return
  fi
  local cand
  cand="$(guest_runner_pid)"
  [ -n "$cand" ] && [ "$cand" -ge "$app_pid" ]
}

stop_pid() {
  local pid="$1"
  [ -n "$pid" ] || return 0
  if kill -0 "$pid" 2>/dev/null; then
    kill -TERM "$pid" 2>/dev/null || true
    local i
    for i in 1 2 3 4 5 6 7 8 9 10; do
      kill -0 "$pid" 2>/dev/null || return 0
      sleep 0.2
    done
    kill -KILL "$pid" 2>/dev/null || true
  fi
}

cleanup() {
  if [ "$cleaned_up" = 1 ]; then
    return
  fi
  cleaned_up=1
  trap - EXIT TERM INT HUP
  stop_pid "$vmfind_pid"
  stop_pid "$tailer_pid"
  stop_pid "$launch_pid"
  stop_pid "$watchdog_pid"
  terminate_app
  wait 2>/dev/null || true
}

trap cleanup EXIT
trap 'cleanup; exit 143' TERM INT HUP

log() { printf '[flutter-x86sim %s] %s\n' "$(date +%H:%M:%S)" "$*" >&2; }
log "start pid=$$ bundle=$bundle_id runner_rel=${runner_rel:-none}"

# Under x86sim, CoreSimulator's com.apple.managedappdistributiond can leak
# gigabytes of RSS after app install/launch and starve the host compiler.
# Keep it bounded for the life of this debug session.
watch_managedapp_rss() {
  local p cmd rss
  while :; do
    for p in $(pgrep -x xpcproxy_sim 2>/dev/null); do
      cmd="$(tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null || true)"
      case "$cmd" in
        *managedappdistributiond*)
          rss="$(awk '/VmRSS/{print $2}' "/proc/$p/status" 2>/dev/null || true)"
          if [ -n "$rss" ] && [ "$rss" -gt 204800 ]; then
            log "killing runaway managedappdistributiond pid=$p rss=${rss}KB"
            kill -KILL "$p" 2>/dev/null || true
          fi
          ;;
      esac
    done
    sleep 1
  done
}
watch_managedapp_rss &
watchdog_pid=$!

# Launch with retries: right after install, FrontBoard can briefly reject the
# launch with "Unknown application display identifier" until LaunchServices
# registration settles. The banner "<bundleId>: <guest pid>" in the console
# log marks a successful launch; the guest PID is the one os_log lines carry
# (not the host Linux PID of the Runner process).
attempt=1
max_attempts=10
stale_pid="$(guest_runner_pid)"
while :; do
  : >"$console_log"
  log "Launching $bundle_id on $DEVICE (attempt $attempt)"
  # Only the first attempt terminates a stale instance. On retries, an app
  # from the previous attempt may still be starting in the background;
  # terminating it here would kill it mid-launch.
  launch_flags=(--terminate-running-process)
  if [ "$attempt" -gt 1 ]; then
    launch_flags=()
  fi
  "$X86SIM_APPIMAGE" x86sim --phone "$DEVICE" launch --console "${launch_flags[@]}" \
    "$bundle_id" "${engine_args[@]}" >"$console_log" 2>&1 &
  launch_pid=$!

  app_pid=""
  rc=0
  deadline=$((SECONDS + 180))
  while [ -z "$app_pid" ]; do
    if ! kill -0 "$launch_pid" 2>/dev/null; then
      wait "$launch_pid" 2>/dev/null
      rc=$?
      break
    fi
    app_pid="$(awk -v b="$bundle_id: " 'index($0, b) == 1 { print $2; exit }' "$console_log" 2>/dev/null)"
    if [ -z "$app_pid" ]; then
      if [ "$SECONDS" -ge "$deadline" ]; then
        rc=124
        break
      fi
      sleep 0.2
    fi
  done

  if [ -n "$app_pid" ]; then
    break
  fi

  # Stop the still-running launcher (banner timeout) so a retry cannot race
  # the previous attempt's half-launched app instance.
  stop_pid "$launch_pid"
  wait "$launch_pid" 2>/dev/null || true

  # The launcher can exit (FrontBoard answer timeout) while the app still
  # launches in the background. Recover its guest pid instead of racing it
  # with a fresh launch that would terminate it mid-startup.
  recovered=""
  for i in $(seq 1 12); do
    cand="$(guest_runner_pid)"
    if [ -n "$cand" ] && [ "$cand" != "$stale_pid" ]; then
      recovered="$cand"
      break
    fi
    sleep 2.5
  done
  if [ -n "$recovered" ]; then
    app_pid="$recovered"
    launch_pid=""
    log "Recovered app guest pid $app_pid from x86sim ps (launcher rc=$rc)"
    break
  fi

  terminate_app
  launch_pid=""
  if [ "$attempt" -ge "$max_attempts" ]; then
    log "x86sim launch failed after $max_attempts attempts (rc=$rc); last console lines:"
    tail -n 15 "$console_log" >&2 2>/dev/null || true
    exit 1
  fi
  log "Launch attempt $attempt failed (rc=$rc), retrying in 4s"
  attempt=$((attempt + 1))
  sleep 4
done
log "App running as guest pid $app_pid; waiting for Dart VM service"

# Mirror app stdout/stderr to Flutter, minus the very noisy translation-layer
# diagnostics that x86sim prints on the same console stream. Polling in the
# main shell (instead of a background `tail | grep` pipeline) avoids orphan
# helpers keeping our stdout pipe open after exit, which would hang the
# Flutter daemon's log reader.
mirror_pos=0
mirror_new_lines() {
  local total
  total=$(wc -l <"$console_log" 2>/dev/null || echo 0)
  if [ "$total" -gt "$mirror_pos" ]; then
    tail -n +"$((mirror_pos + 1))" "$console_log" 2>/dev/null \
      | grep -v -E '^(arm64host|simshim):' || true
    mirror_pos=$total
  fi
}

# Mirror the app's print/debug/error output. Flutter's iOS engine routes Dart
# stdout and stderr (print, debugPrint, FlutterError reports) to os_log as
# "Runner[<pid>:...] (Flutter) flutter: ...", which the --console stream never
# carries. Forward those payloads so the Flutter tool's log reader relays them
# to the Debug Console. Engine chatter such as "[IMPORTANT: ...]" is skipped.
oslog_state="$run_dir/oslog.state"
oslog_poll_file="$run_dir/oslog.poll"
: >"$oslog_state"
last_oslog_poll=-100

mirror_oslog_lines() {
  local pid="$1" last n start raw payload
  timeout -k 2 20 "$X86SIM_APPIMAGE" x86sim --phone "$DEVICE" logs "$bundle_id" \
    --lines 2500 --translator 0 2>/dev/null \
    | awk -v pid="$pid" 'index($0, "Runner[" pid ":") && index($0, "(Flutter) ") { print }' \
    >"$oslog_poll_file" || true
  [ -s "$oslog_poll_file" ] || return 0
  last="$(cat "$oslog_state" 2>/dev/null || true)"
  start=1
  if [ -n "$last" ]; then
    n="$(grep -Fnx -m1 -- "$last" "$oslog_poll_file" 2>/dev/null | cut -d: -f1 || true)"
    if [ -n "$n" ]; then
      start=$((n + 1))
    fi
  fi
  tail -n +"$start" "$oslog_poll_file" | while IFS= read -r raw; do
    payload="${raw#*(Flutter) }"
    case "$payload" in
      "flutter: The Dart VM service is listening on "*) ;;
      "flutter: "* | "[FATAL: "* | "[ERROR: "*) printf '%s\n' "$payload" ;;
    esac
  done
  tail -n 1 "$oslog_poll_file" >"$oslog_state"
}

maybe_mirror_oslog() {
  if [ $((SECONDS - last_oslog_poll)) -ge 2 ]; then
    last_oslog_poll=$SECONDS
    mirror_oslog_lines "$app_pid"
  fi
}

vm_service_port=""
service_auth_disabled=0
for a in "${engine_args[@]}"; do
  case "$a" in
    --vm-service-port=*) vm_service_port="${a#--vm-service-port=}" ;;
    --disable-service-auth-codes=true) service_auth_disabled=1 ;;
  esac
done

find_vm_service() {
  local pid="$1"
  local deadline=$((SECONDS + 300))
  local oslog_file="$run_dir/oslog.txt"
  local out url line opid
  local launcher_checked=0
  while [ "$SECONDS" -lt "$deadline" ]; do
    if [ -n "$launch_pid" ] && ! kill -0 "$launch_pid" 2>/dev/null; then
      # The launch wrapper can exit while the app keeps running; only give up
      # when the guest app itself is gone.
      local alive=0
      for i in 1 2 3 4 5; do
        if guest_app_alive; then
          alive=1
          break
        fi
        sleep 1
      done
      if [ "$launcher_checked" = 0 ]; then
        launcher_checked=1
        log "find_vm_service: launcher gone; app_alive=$alive host_pid=$(host_runner_pid)"
      fi
      if [ "$alive" -ne 1 ]; then
        log "find_vm_service: guest app is gone; aborting"
        exit 1
      fi
    fi
    : >"$oslog_file"
    timeout -k 2 20 "$X86SIM_APPIMAGE" x86sim --phone "$DEVICE" logs "$bundle_id" \
      --lines 1000 --translator 0 >"$oslog_file" 2>/dev/null
    log "find_vm_service: polled os_log ($(wc -c <"$oslog_file" 2>/dev/null || echo 0) bytes)"
    # Take the newest VM-service line whose guest pid is at least the banner
    # pid: this ignores stale lines from previous runs still present in the
    # last-hour os_log store, while accepting a relaunched instance (higher
    # pid) if a terminate-race replaced the first one.
    out="$(grep -F 'The Dart VM service is listening on ' "$oslog_file" 2>/dev/null \
      | tail -n 20 \
      | while IFS= read -r line; do
          opid="$(printf '%s' "$line" | sed -n 's/.*Runner\[\([0-9][0-9]*\):.*/\1/p')"
          if [ -n "$opid" ] && [ "$opid" -ge "$pid" ]; then
            printf '%s\n' "$line"
          fi
        done \
      | tail -n 1)"
    if [ -n "$out" ]; then
      url="${out#*The Dart VM service is listening on }"
      url="${url%%[[:space:]]*}"
      # Also emit without the os_log prefix so Flutter's log reader matches.
      printf 'The Dart VM service is listening on %s\n' "$url"
      log "find_vm_service: VM URL found (guest pid $pid): $url"
      exit 0
    fi
    # Fallback for a fixed VM service port with auth codes disabled: once
    # /getVM answers, the service URL needs no secret token.
    if [ "$service_auth_disabled" = 1 ] && [ -n "$vm_service_port" ]; then
      if curl -s --max-time 2 "http://127.0.0.1:$vm_service_port/getVM" 2>/dev/null \
        | grep -q '"type"'; then
        printf 'The Dart VM service is listening on http://127.0.0.1:%s/\n' "$vm_service_port"
        exit 0
      fi
    fi
    sleep 1
  done
  log "Timed out waiting for the Dart VM service URL for guest pid $pid in os_log"
  exit 1
}

find_vm_service "$app_pid" &
vmfind_pid=$!
mirror_new_lines

# Wait for whichever finishes first: the x86sim launch wrapper, or URL
# discovery. The wrapper normally exits a couple of seconds after the app
# starts while the app itself keeps running, so its exit must not end the
# session.
while kill -0 "$launch_pid" 2>/dev/null && kill -0 "$vmfind_pid" 2>/dev/null; do
  mirror_new_lines
  maybe_mirror_oslog
  sleep 0.5
done

# If the wrapper is gone, still wait for URL discovery: find_vm_service checks
# guest app liveness itself.
if [ -n "$vmfind_pid" ]; then
  wait "$vmfind_pid" 2>/dev/null
  vm_rc=$?
  vmfind_pid=""
  if [ "$vm_rc" -ne 0 ]; then
    log "Could not discover the Dart VM service URL"
    mirror_new_lines
    mirror_oslog_lines "$app_pid"
    exit 1
  fi
fi
log "Dart VM service URL reported to Flutter"

# Reap the launch wrapper if it has exited; a zombie would otherwise linger.
if [ -n "$launch_pid" ] && ! kill -0 "$launch_pid" 2>/dev/null; then
  wait "$launch_pid" 2>/dev/null || true
  launch_pid=""
fi
log "entering log loop: host_pid=$(host_runner_pid) launcher_pid=${launch_pid:-reaped}"

# Stream logs for as long as the guest app runs. Require a few consecutive
# misses before declaring it gone: host process scanning can transiently miss
# while the simulator is busy.
misses=0
loop_count=0
while :; do
  loop_count=$((loop_count + 1))
  if guest_app_alive; then
    misses=0
  else
    misses=$((misses + 1))
    if [ "$misses" -ge 5 ]; then
      log "log loop: guest app gone after $loop_count iterations"
      break
    fi
  fi
  if [ -n "$launch_pid" ] && ! kill -0 "$launch_pid" 2>/dev/null; then
    wait "$launch_pid" 2>/dev/null || true
    launch_pid=""
  fi
  mirror_new_lines
  maybe_mirror_oslog
  if [ $((loop_count % 30)) -eq 0 ]; then
    log "log loop: iter=$loop_count host_pid=$(host_runner_pid) misses=$misses"
  fi
  sleep 1
done

mirror_new_lines
mirror_oslog_lines "$app_pid"
if [ -n "$launch_pid" ]; then
  wait "$launch_pid" 2>/dev/null || true
  launch_pid=""
fi
exit 0
