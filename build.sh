#!/usr/bin/env bash
# Build World of Surf from source on Linux x86_64: the engine (ProtoAus/ftequakers at the commit
# ENGINE.txt pins), its plugins and QuakeC compiler, the game code, and the generated game data.
#
#   ./build.sh            everything; then play with ./ftesurf.sh
#   ./build.sh qc         game code only (after editing src/)
#   ./build.sh engine     engine, plugins and game code
#   ./build.sh data       generated game data only: zone files, map lists, thumbnails, particles
#   ./build.sh deps       check the build dependencies and print the install command for this distro
#   ./build.sh clean      delete the engine's object files, so the next build is a full one
#
#   --engine DIR   build your own ftequakers checkout as it is (default: .build/ftequakers, kept at the pin)
#   --jobs N       parallel compile jobs (default: all CPUs)
#
# Downloads and objects stay in .build/ (ignored by git); the engine binaries go beside ftesurf.sh.
# Windows builds: src/build.ps1, see README.md.
set -euo pipefail

ROOT=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
STATE=$ROOT/.build
ENGINE=$STATE/ftequakers
MANAGED=1
JOBS=$(nproc 2>/dev/null || echo 4)
VULKAN=$STATE/$(awk '$2 ~ /^vulkan-sdk-.*\.tar\.gz$/ { sub(/\.tar\.gz$/, "", $2); print $2 }' "$ROOT/tools/linux/tarballs.sha256")

step() { printf '\n\033[36m==> %s\033[0m\n' "$*"; }
die()  { printf '\033[31mbuild.sh: %s\033[0m\n' "$*" >&2; exit 1; }
pin()  { awk -v k="$1" '$1 == k { print $2; exit }' "$ROOT/ENGINE.txt"; }

MODE=all
while [ $# -gt 0 ]; do
    case $1 in
        all|qc|engine|data|deps|clean) MODE=$1 ;;
        --engine) [ $# -ge 2 ] || die "--engine needs a folder"; ENGINE=$(cd "$2" && pwd) || exit 1; MANAGED=0; shift ;;
        --jobs|-j) [ $# -ge 2 ] && [[ $2 =~ ^[1-9][0-9]*$ ]] || die "--jobs needs a number"; JOBS=$2; shift ;;
        -h|--help|help) awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"; exit 0 ;;
        *) die "unknown argument '$1' (see ./build.sh --help)" ;;
    esac
    shift
done

# ------------------------------------------------------------------ dependencies ---
# pkg-config module -> package: Debian/Ubuntu, Arch. Fedora and openSUSE install pkgconfig(<module>) directly.
declare -A DEB=(
    [zlib]=zlib1g-dev [libpng]=libpng-dev [libjpeg]=libjpeg-dev [ogg]=libogg-dev [vorbis]=libvorbis-dev
    [vorbisfile]=libvorbis-dev [opus]=libopus-dev [speex]=libspeex-dev [speexdsp]=libspeexdsp-dev
    [freetype2]=libfreetype-dev [libzstd]=libzstd-dev [gnutls]=libgnutls28-dev [gl]=libgl-dev [egl]=libegl-dev
    [glesv2]=libgles-dev [x11]=libx11-dev [xcursor]=libxcursor-dev [xi]=libxi-dev [xrandr]=libxrandr-dev
    [xscrnsaver]=libxss-dev [xkbcommon]=libxkbcommon-dev [wayland-client]=libwayland-dev [libdrm]=libdrm-dev
    [alsa]=libasound2-dev [libpulse]=libpulse-dev )
declare -A ARCH=(
    [zlib]=zlib [libpng]=libpng [libjpeg]=libjpeg-turbo [ogg]=libogg [vorbis]=libvorbis [vorbisfile]=libvorbis
    [opus]=opus [speex]=speex [speexdsp]=speexdsp [freetype2]=freetype2 [libzstd]=zstd [gnutls]=gnutls
    [gl]=libglvnd [egl]=libglvnd [glesv2]=libglvnd [x11]=libx11 [xcursor]=libxcursor [xi]=libxi [xrandr]=libxrandr
    [xscrnsaver]=libxss [xkbcommon]=libxkbcommon [wayland-client]=wayland [libdrm]=libdrm [alsa]=alsa-lib
    [libpulse]=libpulse )
MODULES=(zlib libpng libjpeg ogg vorbis vorbisfile opus speex speexdsp freetype2 libzstd gnutls gl egl glesv2
         x11 xcursor xi xrandr xscrnsaver xkbcommon wayland-client libdrm alsa libpulse)

check_deps() {   # $1=report: print the result even when nothing is missing
    local missing_cmd=() missing_pc=() c m id like pkgs
    [ "$(uname -m)" = x86_64 ] || die "the engine build here targets x86_64 Linux, not $(uname -m)"
    for c in git make gcc g++ pkg-config zip python3; do command -v "$c" >/dev/null || missing_cmd+=("$c"); done
    if command -v pkg-config >/dev/null; then
        for m in "${MODULES[@]}"; do pkg-config --exists "$m" || missing_pc+=("$m"); done
    else
        missing_pc=("${MODULES[@]}")
    fi
    if command -v python3 >/dev/null && ! python3 -c 'import lzma, ssl' 2>/dev/null; then
        missing_cmd+=("python3 with the lzma and ssl modules")
    fi
    if [ ${#missing_cmd[@]} -eq 0 ] && [ ${#missing_pc[@]} -eq 0 ]; then
        [ "${1:-}" = report ] && echo "All build dependencies are installed."
        return 0
    fi
    [ ${#missing_cmd[@]} -eq 0 ] || echo "Missing programs: ${missing_cmd[*]}" >&2
    [ ${#missing_pc[@]} -eq 0 ] || echo "Missing libraries (pkg-config names): ${missing_pc[*]}" >&2
    id=; like=
    if [ -r /etc/os-release ]; then id=$(. /etc/os-release; echo "${ID:-}"); like=$(. /etc/os-release; echo "${ID_LIKE:-}"); fi
    echo "Install them with:" >&2
    case " $id $like " in
        *" debian "*|*" ubuntu "*)
            pkgs="build-essential git pkg-config zip python3 ca-certificates"
            for m in "${missing_pc[@]}"; do pkgs+=" ${DEB[$m]}"; done
            echo "  sudo apt install $(tr ' ' '\n' <<<"$pkgs" | awk '!seen[$0]++' | tr '\n' ' ')" >&2 ;;
        *" arch "*)
            pkgs="base-devel git zip python"
            for m in "${missing_pc[@]}"; do pkgs+=" ${ARCH[$m]}"; done
            echo "  sudo pacman -S --needed $(tr ' ' '\n' <<<"$pkgs" | awk '!seen[$0]++' | tr '\n' ' ')" >&2 ;;
        *" fedora "*|*" rhel "*)
            pkgs="gcc gcc-c++ make git zip python3 pkgconf-pkg-config"
            for m in "${missing_pc[@]}"; do pkgs+=" 'pkgconfig($m)'"; done
            echo "  sudo dnf install $pkgs" >&2 ;;
        *" suse "*|*" opensuse "*)
            pkgs="gcc gcc-c++ make git zip python3 pkg-config"
            for m in "${missing_pc[@]}"; do pkgs+=" 'pkgconfig($m)'"; done
            echo "  sudo zypper install $pkgs" >&2 ;;
        *)  echo "  your distribution's compiler (gcc, g++, make), git, zip, python3, pkg-config, and the" >&2
            echo "  development packages that provide the pkg-config modules listed above" >&2 ;;
    esac
    exit 1
}

# ------------------------------------------------------------------ engine source ---
engine_source() {
    local want repo head
    want=$(pin commit); repo=$(pin repo)
    [[ $want =~ ^[0-9a-f]{40}$ ]] && [ -n "$repo" ] || die "ENGINE.txt has no repo/commit pin"
    if [ $MANAGED = 0 ]; then
        [ -f "$ENGINE/engine/Makefile" ] || die "$ENGINE is not an ftequakers checkout (no engine/Makefile)"
        head=$(git -C "$ENGINE" rev-parse HEAD 2>/dev/null || echo unknown)
        [ "$head" = "$want" ] || echo "note: $ENGINE is at $head; ENGINE.txt pins $want" >&2
        return
    fi
    mkdir -p "$STATE"
    if [ ! -d "$ENGINE/.git" ]; then
        step "engine source: $repo (commit history only; files for the pinned commit)"
        rm -rf -- "$ENGINE"
        git clone -q --filter=tree:0 --no-checkout "$repo" "$ENGINE"
    fi
    # A --no-checkout clone already has HEAD (the default branch) but no files.
    if [ -f "$ENGINE/engine/Makefile" ]; then
        head=$(git -C "$ENGINE" rev-parse -q --verify HEAD 2>/dev/null || true)
        [ "$head" = "$want" ] && return
        [ -z "$(git -C "$ENGINE" status --porcelain --untracked-files=no)" ] ||
            die "$ENGINE has local changes and ENGINE.txt now pins $want.
Move your work to your own checkout and build it with --engine DIR, or discard it."
    fi
    git -C "$ENGINE" cat-file -e "$want^{commit}" 2>/dev/null || git -C "$ENGINE" fetch -q --filter=tree:0 origin "$want"
    step "engine source: checking out $want ($(pin tag))"
    git -C "$ENGINE" -c advice.detachedHead=false checkout -q --detach "$want"
    # The Makefiles do not track header dependencies: a new engine commit needs a full rebuild.
    rm -rf -- "$ENGINE/engine/release"
}

vulkan_headers() {
    [ -f "$VULKAN/include/vulkan/vulkan.h" ] && return
    step "Vulkan headers (pinned in tools/linux/tarballs.sha256)"
    python3 -I "$ROOT/tools/linux/srcbuild.py" vulkan "$ROOT" "$VULKAN"
}

# ------------------------------------------------------------------ engine ---
build_engine() {
    local E=$ENGINE/engine REL=$ENGINE/engine/release rev date mk
    # The Makefile reads this folder's existence as "makelibs ran" and stops using the system freetype.
    [ ! -e "$E/libs-x86_64-pc-linux-gnu" ] ||
        die "remove $E/libs-x86_64-pc-linux-gnu first: it makes the engine Makefile skip the system libraries"
    vulkan_headers
    export CPATH="$VULKAN/include${CPATH:+:$CPATH}"
    # GCC 14+ turned these two warnings into errors; the engine predates that.
    export WARNINGFLAGS="-Wall -Wno-pointer-sign -Wno-unknown-pragmas -Wno-format-zero-length -Wno-strict-aliasing -Wno-error=incompatible-pointer-types -Wno-error=implicit-function-declaration"
    # The same version stamp as release builds (servers read the patch number out of it).
    rev="git-$(( $(git -C "$ENGINE" rev-list --count HEAD) + 29 ))-$(git -C "$ENGINE" describe --long --always --dirty)"
    date=$(git -C "$ENGINE" log -1 --format=%cs HEAD)
    mk=(make -C "$E" -j"$JOBS" FTE_TARGET=linux64 "SVN_VERSION=$rev" "SVN_DATE=$date")
    echo "engine $rev, $JOBS jobs"

    step "hl2 plugin shader header"
    [ -x "$E/shaders/generatebuiltinsl" ] || (cd "$E/shaders" && gcc -O2 -o generatebuiltinsl generatebuiltinsl.c)
    # A managed checkout keeps the committed header, as release builds do; your own checkout regenerates it.
    [ $MANAGED = 0 ] || touch "$ENGINE/plugins/hl2/mat_vmt_progs.h"
    make -C "$ENGINE/plugins/hl2" >/dev/null

    step "engine client";              "${mk[@]}" m-rel
    step "dedicated server";           "${mk[@]}" sv-rel
    step "QuakeC compiler (fteqcc)";   "${mk[@]}" qcc-rel
    step "plugins: hl2 (Source content), ui_imgui (run graphs)"
    "${mk[@]}" plugins-rel NATIVE_PLUGINS="hl2 ui_imgui" HL2_ZSTD_CFLAGS=-DHAVE_ZSTD HL2_ZSTD_LDFLAGS=-lzstd

    step "install the engine beside ftesurf.sh"
    install -m755 "$REL/fteqw64" "$ROOT/ftesurf64"
    install -m755 "$REL/fteqw-sv64" "$ROOT/fteqw-sv64"
    install -m755 "$REL/fteplug_hl2_amd64.so" "$ROOT/fteplug_hl2_amd64.so"
    install -m755 "$REL/fteplug_ui_imgui_amd64.so" "$ROOT/fteplug_ui_imgui_amd64.so"
    grep -a -o -m1 'git-[0-9]*-[A-Za-z0-9._-]*' "$ROOT/ftesurf64" || true
}

# ------------------------------------------------------------------ QuakeC ---
build_qc() {
    local qcc ver src out rc args warnings=0 n
    qcc=$ENGINE/engine/release/fteqcc64
    [ -x "$qcc" ] || qcc=$(command -v fteqcc64 || command -v fteqcc || true)
    [ -n "$qcc" ] || die "no QuakeC compiler yet: run ./build.sh (or ./build.sh engine) first"
    ver=$(tr -d '[:space:]' < "$ROOT/VERSION")
    [[ $ver =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION is '$ver', not a release number"
    step "QuakeC ($qcc)"
    for src in sv_progs cl_progs m_progs; do
        args=(-max_strings 4194304 -srcfile "$src.src")
        if [ $src = cl_progs ] && ! "$qcc" -Fomitarraydefs --help 2>&1 | grep -q 'Unrecognised flag parameter'; then
            args+=(-Fomitarraydefs)
        fi
        [ $src = cl_progs ] && args+=("-DHUD_RELEASE_VERSION=\"$ver\"")
        # A self-built menu never auto-installs a release over itself (release.ps1 builds with 0).
        [ $src = m_progs ] && args+=("-DUI_MENU_VERSION=\"$ver\"" -DUI_MENU_DEVELOPMENT=1)
        rc=0; out=$(cd "$ROOT/src" && "$qcc" "${args[@]}" 2>&1) || rc=$?
        [ $rc -eq 0 ] || { echo "$out" | tail -30; die "fteqcc failed on src/$src.src"; }
        # fteqcc spells some warnings "warning Q302:" with no colon: match the word, any case.
        n=$(grep -i warning <<<"$out" | grep -v -i -c '^Done\.' || true)
        warnings=$(( warnings + n ))
        grep -i warning <<<"$out" | grep -v -i '^Done\.' || true
        echo "    $src.src ok"
    done
    # fteqcc can place a file-scope global inside a function's frame without a warning (P1718).
    rc=0; out=$(python3 -I "$ROOT/tools/qcframes.py" "$ROOT"/ftesurf/{qwprogs,csprogs,menu}.dat --src "$ROOT/src" 2>&1) || rc=$?
    [ $rc -eq 0 ] || { echo "$out"; die "tools/qcframes.py exit $rc: do not use these progs"; }
    echo "    qcframes ok; $warnings warning(s)"
}

game_data() {
    step "game data from the official release (zones, map lists, thumbnails, particles)"
    python3 -I "$ROOT/tools/linux/srcbuild.py" data "$ROOT" "$STATE"
}

# ------------------------------------------------------------------ main ---
case $MODE in
    deps)   check_deps report ;;
    clean)  rm -rf -- "$ENGINE/engine/release"; echo "engine objects removed: the next build is a full one" ;;
    qc)     command -v python3 >/dev/null || die "python3 is not installed"; build_qc ;;
    data)   command -v python3 >/dev/null && command -v git >/dev/null || die "needs python3 and git"; game_data ;;
    engine) check_deps; engine_source; build_engine; build_qc ;;
    all)
        check_deps; engine_source; build_engine; build_qc
        game_data || echo "warning: game data not updated (above); the game runs, but maps may lack zones and thumbnails" >&2
        ;;
esac
case $MODE in
    engine|all|qc)
        step "done"
        echo "Play: ./ftesurf.sh    (./ftesurf.sh --debug writes ftesurf/logs/qconsole.log)"
        echo "Maps and their content come from your Steam games (Momentum Mod, Counter-Strike: Source): see README.md."
        if [ -e "$ROOT/WOS-Launcher" ]; then
            echo "note: WOS-Launcher is here, so ftesurf.sh starts it, and it can restore the release's own engine" \
                 "and game files over this build. Run ./ftesurf64 to start this build directly." >&2
        fi ;;
esac
