#!/usr/bin/env sh
set -eu

ROOT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
BUILD_DIR=${WINUAE_BUILD_DIR:-/tmp/winuae_cmake_build}
EXE=${WINUAE_EXE:-"$BUILD_DIR/winuae"}
ROM=${WINUAE_KICKSTART_ROM:-}
M68K_CC=${WINUAE_M68K_CC:-m68k-amigaos-gcc}
RUN_SECONDS=${WINUAE_SMOKE_SECONDS:-30}

if [ ! -f "$ROM" ]; then
    echo "Set WINUAE_KICKSTART_ROM to an A1200 Kickstart ROM." >&2
    exit 2
fi
if [ ! -x "$EXE" ]; then
    echo "Build winuae_unix or set WINUAE_EXE to the emulator executable." >&2
    exit 2
fi

WORKDIR=$(mktemp -d "${TMPDIR:-/tmp}/winuae_record_lock.XXXXXX")
LOG=${WINUAE_SMOKE_LOG:-"$WORKDIR/winuae.log"}
pid=
cleanup() {
    if [ -n "$pid" ]; then
        kill -INT "$pid" 2>/dev/null || true
        wait "$pid" || true
    fi
    if [ "${WINUAE_KEEP_SMOKE_WORKDIR:-0}" = 1 ]; then
        echo "Keeping record lock smoke workdir: $WORKDIR" >&2
    else
        rm -rf "$WORKDIR"
    fi
}
trap 'cleanup' EXIT
trap 'exit 1' INT TERM

SYSTEM="$WORKDIR/System"
mkdir -p "$SYSTEM/S"
"$M68K_CC" -noixemul -O2 -o "$SYSTEM/record-lock" "$ROOT_DIR/tools/amiga/record-lock-regression.c"
printf x > "$SYSTEM/data"
echo 'DH0:record-lock >DH0:result' > "$SYSTEM/S/Startup-Sequence"

HOME="$WORKDIR" SDL_AUDIODRIVER=${SDL_AUDIODRIVER:-dummy} SDL_VIDEODRIVER=${SDL_VIDEODRIVER:-dummy} \
    "$EXE" -s use_gui=no -s "kickstart_rom_file=$ROM" \
    -s chipset=aga -s chipset_compatible=A1200 -s cpu_model=68020 \
    -s chipmem_size=4 -s cachesize=0 -s sound_output=none \
    -s "filesystem2=rw,DH0:System:$SYSTEM,1" > "$LOG" 2>&1 &
pid=$!

while [ ! -s "$SYSTEM/result" ] && [ "$RUN_SECONDS" -gt 0 ] && kill -0 "$pid" 2>/dev/null; do
    sleep 1
    RUN_SECONDS=$((RUN_SECONDS - 1))
done
if [ ! -s "$SYSTEM/result" ]; then
    echo "No record lock result from the guest" >&2
    tail -n 20 "$LOG" >&2
    exit 1
fi
cat "$SYSTEM/result"
grep -qx PASS "$SYSTEM/result"
