#!/usr/bin/env bash
# Jo Academy Windows Electron viewer bootstrapper for Linux.
set -Eeuo pipefail

PROJECT_URL='https://github.com/adnangamer355/joacademy-linux'
DOWNLOAD_URL='https://www.joacademy.com/download-desktop-app/windows'
GE_API='https://api.github.com/repos/GloriousEggroll/proton-ge-custom/releases/latest'
APP_PARENT="$HOME/.local/share"
APP_DIR="$APP_PARENT/joacademy-app"
PROTON_DIR="$APP_PARENT/joacademy-proton"
PROTON_PREFIX="$HOME/.proton-joacademy"
BIN_DIR="$HOME/.local/bin"
DESKTOP_DIR="$HOME/.local/share/applications"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
INSTALLER_DIR="${JOACADEMY_INSTALLER_DIR:-$SCRIPT_DIR/installers}"
TMP_DIR=''
STAGE_DIR=''
BACKUP_DIR=''
INSTALLER=''
MAC_INSTALLER=''

log() { printf '\n==> %s\n' "$*"; }
fail() {
    local summary="$1" why="${2:-No additional diagnostic information.}" fix="${3:-Review the log and try again.}"
    printf '\n[ERROR] %s\nWhy: %s\nFix: %s\nProject: %s\n' "$summary" "$why" "$fix" "$PROJECT_URL" >&2
    exit 1
}
on_error() {
    local status=$1 line=$2 command=$3
    trap - ERR
    printf '\n[UNEXPECTED ERROR] Command failed (exit %s) at line %s:\n  %s\n' "$status" "$line" "$command" >&2
    printf 'The script stopped instead of continuing with a potentially incomplete setup.\n' >&2
    printf 'Project: %s\n' "$PROJECT_URL" >&2
    exit "$status"
}
cleanup() {
    local status=$?
    set +e
    [[ -z "$TMP_DIR" || ! -d "$TMP_DIR" ]] || rm -rf -- "$TMP_DIR"
    [[ -z "$STAGE_DIR" || ! -d "$STAGE_DIR" ]] || rm -rf -- "$STAGE_DIR"
    # If replacing the app was interrupted before the new directory was installed, restore the old one.
    if [[ -n "$BACKUP_DIR" && -d "$BACKUP_DIR" && ! -e "$APP_DIR" ]]; then
        mv -- "$BACKUP_DIR" "$APP_DIR" || printf '[WARNING] Could not restore previous app from %s\n' "$BACKUP_DIR" >&2
    fi
    exit "$status"
}
trap 'on_error "$?" "$LINENO" "$BASH_COMMAND"' ERR
trap cleanup EXIT

[[ "$(uname -m)" == x86_64 ]] || fail 'Unsupported system architecture' "This Windows Electron/Proton setup currently targets x86_64 Linux; detected $(uname -m)." 'Use an x86_64 Linux installation.'

find_installer() {
    local candidate
    local -a roots=()
    roots+=("$INSTALLER_DIR" "$SCRIPT_DIR" "$PWD" "$HOME/Downloads")
    # Avoid duplicate roots while preserving the intended search order.
    for candidate in "${roots[@]}"; do
        [[ -d "$candidate" ]] || continue
        INSTALLER="$(find "$candidate" -maxdepth 1 -type f \( -iname '*joacademy*setup*.exe' -o -iname '*joacademy*.exe' \) -print 2>/dev/null | sort -V | tail -n 1 || true)"
        [[ -n "$INSTALLER" ]] && return 0
    done
    for candidate in "${roots[@]}"; do
        [[ -d "$candidate" ]] || continue
        MAC_INSTALLER="$(find "$candidate" -maxdepth 1 -type f -iname '*joacademy*.dmg' -print -quit 2>/dev/null || true)"
        [[ -n "$MAC_INSTALLER" ]] && return 1
    done
    return 1
}

log 'Looking for the official Windows installer'
mkdir -p "$INSTALLER_DIR" || fail 'Could not create the installer folder' "The directory $INSTALLER_DIR could not be created." 'Check the project folder permissions or set JOACADEMY_INSTALLER_DIR to a writable folder.'
if [[ -n "${1:-}" ]]; then
    INSTALLER=$1
else
    find_installer || true
fi

if [[ -z "$INSTALLER" || ! -f "$INSTALLER" ]]; then
    if [[ -n "$MAC_INSTALLER" ]]; then
        printf '\nFound a macOS installer, not a Windows installer: %s\n' "$MAC_INSTALLER"
        printf 'A .dmg cannot be run with Proton. You need the Windows .exe.\n'
    else
        printf '\nNo Jo Academy Windows installer was found.\n'
    fi
    printf 'Expected folder: %s\n' "$INSTALLER_DIR"
    printf 'Download the Windows .exe from:\n  %s\n' "$DOWNLOAD_URL"
    printf 'Save it in that folder (not the macOS .dmg), then run this script again.\n'
    if [[ -t 0 ]]; then
        read -r -p 'Press Enter after placing the Windows installer there, or Ctrl+C to cancel: '
        find_installer || true
    fi
fi
[[ -n "$INSTALLER" && -f "$INSTALLER" ]] || fail 'Windows installer not found' "No installer file was supplied or found in $INSTALLER_DIR, the project directory, or ~/Downloads." "Download the Windows .exe from $DOWNLOAD_URL, put it in '$INSTALLER_DIR', and rerun ./run.sh. You may also pass its full path: ./run.sh /path/to/file.exe"
INSTALLER="$(realpath -- "$INSTALLER")"
case "${INSTALLER,,}" in
    *.dmg) fail 'A macOS installer was selected' "The file '$INSTALLER' is a macOS disk image, not a Windows installer." "Download the Windows .exe from $DOWNLOAD_URL and place it in '$INSTALLER_DIR'." ;;
    *.exe) ;;
    *) fail 'Unsupported installer file type' "The selected file does not have a .exe extension: $INSTALLER" 'Use the official Windows .exe installer. The macOS .dmg cannot run under Proton.' ;;
esac
printf 'Installer candidate: %s\n' "$INSTALLER"

log 'Checking required Linux tools and runtime libraries'
SEVENZIP=''
if command -v 7z >/dev/null 2>&1; then SEVENZIP=$(command -v 7z)
elif command -v 7zz >/dev/null 2>&1; then SEVENZIP=$(command -v 7zz)
fi

missing=()
[[ -n "$SEVENZIP" ]] || missing+=(7-Zip)
for c in git curl python3 tar xdg-mime update-desktop-database strings realpath readelf sha512sum; do
    command -v "$c" >/dev/null 2>&1 || missing+=("$c")
done

# Proton's 32-bit compatibility support is required by components used by the
# Windows application, even though Jo Academy.exe itself is PE32+ x86-64.
NEED_I386_RUNTIME=0
if command -v dpkg-query >/dev/null 2>&1; then
    dpkg-query -W -f='${db:Status-Status}' libc6:i386 2>/dev/null | grep -qx installed || NEED_I386_RUNTIME=1
    dpkg-query -W -f='${db:Status-Status}' libfreetype6:i386 2>/dev/null | grep -qx installed || NEED_I386_RUNTIME=1
    dpkg-query -W -f='${db:Status-Status}' libfontconfig1:i386 2>/dev/null | grep -qx installed || NEED_I386_RUNTIME=1
fi
if command -v pacman >/dev/null 2>&1; then
    for pkg in lib32-glibc lib32-freetype2 lib32-fontconfig; do
        pacman -Qq "$pkg" >/dev/null 2>&1 || NEED_I386_RUNTIME=1
    done
elif command -v rpm >/dev/null 2>&1; then
    for pkg in glibc.i686 freetype.i686 fontconfig.i686; do
        rpm -q "$pkg" >/dev/null 2>&1 || NEED_I386_RUNTIME=1
    done
fi

if ((${#missing[@]})) || ((NEED_I386_RUNTIME)); then
    printf '\nThe following prerequisites are missing:\n'
    ((${#missing[@]})) && printf '  - %s\n' "${missing[@]}"
    if ((NEED_I386_RUNTIME)); then
        printf '  - 32-bit glibc, FreeType, and Fontconfig runtime libraries\n'
    fi
    command -v sudo >/dev/null 2>&1 || fail 'sudo is required to install dependencies' \
        'Required tools or runtime libraries are missing, and sudo was not found.' \
        'Install the listed dependencies manually using your distribution package manager, then rerun ./run.sh.'
    [[ -t 0 ]] || fail 'Interactive dependency confirmation is required' \
        'The script cannot show the package transaction and obtain your approval without an interactive terminal.' \
        'Run ./run.sh from a terminal. No packages have been installed by this script.'

    printf '\n[DEPENDENCY NOTICE]\n'
    printf 'The package manager is about to install the prerequisites listed below.\n'
    printf 'Review its complete transaction carefully before accepting it.\n'
    printf 'On rolling-release distributions, this may also require system upgrades\n'
    printf 'or repository synchronization. This script will NOT auto-confirm anything.\n\n'

    if command -v apt-get >/dev/null 2>&1; then
        APT_PACKAGES=(git curl python3 tar p7zip-full xdg-utils desktop-file-utils binutils coreutils findutils grep sed util-linux file)
        if ((NEED_I386_RUNTIME)); then
            if ! dpkg --print-foreign-architectures | grep -qx i386; then
                printf 'Enabling the i386 package architecture is required for Proton compatibility.\n'
                sudo dpkg --add-architecture i386 || fail 'Could not enable i386 architecture' \
                    'dpkg --add-architecture i386 failed.' 'Check package-manager permissions and dpkg configuration.'
            fi
            APT_PACKAGES+=(libc6:i386 libfreetype6:i386 libfontconfig1:i386)
        fi
        printf 'APT packages: %s\n' "${APT_PACKAGES[*]}"
        sudo apt-get update || fail 'Package index refresh failed' \
            'apt-get update returned an error.' 'Check network access and repository configuration, then retry.'
        sudo apt-get install "${APT_PACKAGES[@]}" || fail 'Dependency installation failed' \
            'APT returned a non-zero status. No automatic confirmation was supplied.' \
            'Review the package-manager output, resolve conflicts or missing repositories, install the dependencies, and rerun.'
    elif command -v pacman >/dev/null 2>&1; then
        PACMAN_PACKAGES=(git curl python 7zip tar xdg-utils desktop-file-utils binutils coreutils findutils grep sed util-linux file)
        PACMAN_PACKAGES+=(glibc freetype2 fontconfig lib32-glibc lib32-freetype2 lib32-fontconfig)
        printf 'Pacman packages: %s\n' "${PACMAN_PACKAGES[*]}"
        printf '\nWARNING: Arch Linux does not support partial upgrades. Pacman will perform a full\n'
        printf 'system synchronization/upgrade with -Syu before installing these packages.\n'
        printf 'This can update many packages on a rolling-release system. Inspect the\n'
        printf 'transaction carefully and answer no if you do not want to proceed.\n'
        sudo pacman -Syu --needed "${PACMAN_PACKAGES[@]}" || fail 'Dependency installation or system upgrade failed' \
            'Pacman returned a non-zero status or the transaction was declined.' \
            'Review pacman output. Resolve repository/multilib configuration or package conflicts, then rerun when the system is in a consistent state.'
    elif command -v dnf >/dev/null 2>&1; then
        DNF_PACKAGES=(git curl python3 tar p7zip-plugins xdg-utils desktop-file-utils binutils coreutils findutils grep sed util-linux file glibc.i686 freetype.i686 fontconfig.i686)
        printf 'DNF packages: %s\n' "${DNF_PACKAGES[*]}"
        sudo dnf install "${DNF_PACKAGES[@]}" || fail 'Dependency installation failed' \
            'DNF returned a non-zero status or the transaction was declined.' \
            'Review the DNF transaction and repository output, resolve conflicts, and rerun.'
    elif command -v zypper >/dev/null 2>&1; then
        ZYPPER_PACKAGES=(git curl python3 tar p7zip xdg-utils desktop-file-utils binutils coreutils findutils grep sed util-linux file glibc-32bit freetype2-32bit fontconfig-32bit)
        printf 'Zypper packages: %s\n' "${ZYPPER_PACKAGES[*]}"
        sudo zypper install "${ZYPPER_PACKAGES[@]}" || fail 'Dependency installation failed' \
            'Zypper returned a non-zero status or the transaction was declined.' \
            'Review the Zypper transaction and repository output, resolve conflicts, and rerun.'
    else
        fail 'Cannot install dependencies automatically' \
            'No supported package manager (apt, pacman, dnf, zypper) was detected.' \
            'Install Git, curl, Python 3, tar, 7-Zip, XDG utilities, desktop-file-utils, binutils, and the 32-bit glibc/FreeType/Fontconfig libraries manually.'
    fi
fi

if command -v 7z >/dev/null 2>&1; then SEVENZIP=$(command -v 7z)
elif command -v 7zz >/dev/null 2>&1; then SEVENZIP=$(command -v 7zz)
else fail '7-Zip is still unavailable' 'The package installation did not provide either 7z or 7zz.' 'Install the 7zip package for your distribution and retry.'
fi
for c in git curl python3 tar xdg-mime update-desktop-database strings realpath readelf sha512sum; do
    command -v "$c" >/dev/null 2>&1 || fail "Required command '$c' is missing" 'Dependency installation did not provide the expected executable.' "Install the package providing '$c' and retry."
done
if command -v dpkg-query >/dev/null 2>&1; then
    for pkg in libc6:i386 libfreetype6:i386 libfontconfig1:i386; do
        dpkg-query -W -f='${db:Status-Status}' "$pkg" 2>/dev/null | grep -qx installed ||
            fail "Required 32-bit runtime package '$pkg' is missing" \
                "The package manager did not install the required Proton compatibility library." \
                "Install $pkg with APT and rerun ./run.sh."
    done
    [[ -e /lib/ld-linux.so.2 ]] || fail 'The 32-bit ELF loader is missing' \
        'libc6:i386 is installed or was expected, but /lib/ld-linux.so.2 is unavailable.' \
        'Repair the i386 glibc installation using your distribution package manager.'
fi

log 'Validating the installer before changing any existing installation'
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/joacademy.XXXXXXXX")"
ARCHIVE_LIST="$TMP_DIR/archive-list.txt"
if ! "$SEVENZIP" l "$INSTALLER" >"$ARCHIVE_LIST" 2>&1; then
    fail 'The selected .exe is not a readable archive' "7-Zip could not list '$INSTALLER'; it may be an HTML download page, incomplete download, or unrelated executable." "Download the Windows installer again from $DOWNLOAD_URL."
fi
if ! grep -Eiq 'app-64\.7z' "$ARCHIVE_LIST"; then
    fail 'This does not look like the expected Jo Academy installer' "The archive listing does not contain the expected nested app-64.7z payload. File name alone is not treated as proof." "Get the current Windows installer from $DOWNLOAD_URL. If Jo Academy changed its installer format, inspect the new layout before updating this script."
fi

log 'Extracting and validating the application in a temporary directory'
mkdir -p "$TMP_DIR/outer" "$APP_PARENT"
if ! "$SEVENZIP" x "$INSTALLER" "-o$TMP_DIR/outer" -y >"$TMP_DIR/extract-outer.log" 2>&1; then
    cat "$TMP_DIR/extract-outer.log" >&2
    fail 'Could not extract the outer installer' '7-Zip returned an extraction error.' 'Re-download the installer and check free disk space.'
fi
INNER_7Z="$(find "$TMP_DIR/outer" -type f -name app-64.7z -print -quit)"
[[ -n "$INNER_7Z" ]] || fail 'The nested application archive is missing' 'The outer installer listing mentioned app-64.7z, but extraction did not produce it.' 'Download the official Windows installer again; if the layout changed, the script needs updating.'
STAGE_DIR="$APP_PARENT/joacademy-app.new.$$"
mkdir -p "$STAGE_DIR"
if ! "$SEVENZIP" x "$INNER_7Z" "-o$STAGE_DIR" -y >"$TMP_DIR/extract-inner.log" 2>&1; then
    cat "$TMP_DIR/extract-inner.log" >&2
    fail 'Could not extract the application payload' '7-Zip failed to unpack app-64.7z.' 'Re-download the installer and check free disk space.'
fi
EXE_PATH="$(find "$STAGE_DIR" -type f -iname 'Jo Academy.exe' -print -quit)"
ASAR_PATH="$(find "$STAGE_DIR" -type f -path '*/resources/app.asar' -print -quit)"
[[ -n "$EXE_PATH" && -n "$ASAR_PATH" ]] || fail 'The extracted files do not match the expected app layout' 'Jo Academy.exe and resources/app.asar were not both found.' 'Do not install this build; verify the official Windows installer format.'
if ! strings "$ASAR_PATH" | grep -F 'joacademy-desktop://' >/dev/null; then
    fail 'The expected deep-link scheme was not found' 'The app.asar does not contain the literal joacademy-desktop:// scheme.' 'The app may have changed its protocol. Inspect the new app bundle before proceeding.'
fi
EXE_REL="${EXE_PATH#"$STAGE_DIR"/}"

log 'Locating Proton (Steam Proton first, then standalone GE-Proton)'
STEAM_CLIENT_DIR="$HOME/.local/share/Steam"
SEARCH_PATHS=("$HOME/.steam" "$HOME/.local/share/Steam" "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam")
PROTON_BIN=''
for base in "${SEARCH_PATHS[@]}"; do
    [[ -d "$base" ]] || continue
    PROTON_BIN="$(find "$base" -maxdepth 8 -type f -path '*/Proton - Experimental/proton' -print -quit 2>/dev/null || true)"
    [[ -n "$PROTON_BIN" ]] && break
done
if [[ -z "$PROTON_BIN" ]]; then
    for base in "${SEARCH_PATHS[@]}"; do
        [[ -d "$base" ]] || continue
        PROTON_BIN="$(find "$base" -maxdepth 8 -type f -path '*/Proton*/proton' -print 2>/dev/null | sort -V | tail -n 1 || true)"
        [[ -n "$PROTON_BIN" ]] && break
    done
fi
if [[ -z "$PROTON_BIN" ]]; then
    mkdir -p "$PROTON_DIR"
    API_JSON="$TMP_DIR/ge-release.json"
    curl -fLsS --retry 3 -H 'Accept: application/vnd.github+json' "$GE_API" -o "$API_JSON" || fail 'Could not retrieve GE-Proton release information' 'The GitHub Releases API request failed.' 'Check internet access or install Steam and Proton Experimental, then retry.'
    # Select the archive for this machine explicitly. Never take the first .tar.gz:
    # current GE-Proton releases can publish both x86_64 and aarch64 builds.
    case "$(uname -m)" in
        x86_64) GE_ARCH_SUFFIX='-x86_64.tar.gz' ;;
        *) fail 'No supported GE-Proton architecture' "This script expects x86_64 Linux; detected $(uname -m)." 'Use an x86_64 Linux installation.' ;;
    esac
    GE_ASSET_INFO="$(python3 - "$API_JSON" "$GE_ARCH_SUFFIX" <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding='utf-8') as stream:
        release = json.load(stream)
except Exception as exc:
    raise SystemExit(f'Invalid GitHub release JSON: {exc}')

suffix = sys.argv[2]
assets = release.get('assets', [])
archive = next((a for a in assets
                if a.get('name', '').startswith('GE-Proton')
                and a.get('name', '').endswith(suffix)
                and a.get('browser_download_url', '').startswith('https://github.com/')),
               None)
if archive is None:
    raise SystemExit(f'No GE-Proton archive ending in {suffix!r} exists in the latest release')
name = archive['name']
checksum_name = name[:-7] + '.sha512sum'
checksum = next((a for a in assets
                 if a.get('name') == checksum_name
                 and a.get('browser_download_url', '').startswith('https://github.com/')),
                None)
if checksum is None:
    raise SystemExit(f'Missing SHA-512 checksum asset {checksum_name!r}')
print(name + '\t' + archive['browser_download_url'] + '\t' + checksum['browser_download_url'])
PY
)" || fail 'Could not select the correct GE-Proton build' 'The GitHub release metadata did not contain a matching x86_64 archive and checksum. The script will not fall back to an ARM64 build.' 'Check the GE-Proton releases page for an x86_64 build, then retry.'
    IFS=$'\t' read -r GE_ARCHIVE_NAME GE_URL GE_CHECKSUM_URL <<< "$GE_ASSET_INFO"
    [[ "$GE_ARCHIVE_NAME" == *"$GE_ARCH_SUFFIX" ]] || fail 'GE-Proton architecture selection failed' "Selected unexpected archive: $GE_ARCHIVE_NAME" 'Report this release metadata to the project maintainers.'
    GE_RELEASE_NAME="${GE_ARCHIVE_NAME%.tar.gz}"
    GE_INSTALL_DIR="$PROTON_DIR/$GE_RELEASE_NAME"
    GE_ARCHIVE="$TMP_DIR/$GE_ARCHIVE_NAME"
    GE_CHECKSUM="$TMP_DIR/$GE_ARCHIVE_NAME.sha512sum"

    # Reuse only a previously installed runner whose bundled Wine ELF is x86-64.
    GE_WINE="$GE_INSTALL_DIR/files/bin/wine"
    if [[ -x "$GE_WINE" ]] && readelf -h "$GE_WINE" 2>/dev/null | grep -Eq 'Machine:.*(Advanced Micro Devices X86-64|X86-64)'; then
        printf '    Reusing validated %s\n' "$GE_RELEASE_NAME"
    else
        # This directory is owned by this script and named for the exact release.
        [[ ! -e "$GE_INSTALL_DIR" ]] || rm -rf -- "$GE_INSTALL_DIR"
        curl -fLsS --retry 3 "$GE_URL" -o "$GE_ARCHIVE" || fail 'GE-Proton download failed' "Could not download $GE_ARCHIVE_NAME." 'Check your connection and retry.'
        curl -fLsS --retry 3 "$GE_CHECKSUM_URL" -o "$GE_CHECKSUM" || fail 'Could not download GE-Proton checksum' 'The release checksum asset could not be retrieved.' 'Check your connection and retry.'
        (cd "$TMP_DIR" && sha512sum -c "$(basename "$GE_CHECKSUM")") || fail 'GE-Proton checksum verification failed' 'The downloaded archive does not match the official SHA-512 checksum.' 'Delete the incomplete download and retry; do not extract an unverified archive.'
        tar -tzf "$GE_ARCHIVE" >/dev/null || fail 'Downloaded GE-Proton archive is invalid' 'The downloaded file is not a readable gzip tar archive.' 'Delete the incomplete download and retry.'
        tar -xzf "$GE_ARCHIVE" -C "$PROTON_DIR" || fail 'Could not unpack GE-Proton' 'tar failed while extracting the release.' 'Check free disk space and permissions, then retry.'
    fi
    [[ -x "$GE_INSTALL_DIR/proton" ]] || fail 'GE-Proton runner is missing' "Expected $GE_INSTALL_DIR/proton after extraction." 'Check the downloaded release archive layout and report the issue.'
    GE_WINE="$GE_INSTALL_DIR/files/bin/wine"
    [[ -x "$GE_WINE" ]] || fail 'GE-Proton Wine binary is missing' "Expected executable $GE_WINE." 'Check the downloaded release archive layout and report the issue.'
    if ! readelf -h "$GE_WINE" 2>/dev/null | grep -Eq 'Machine:.*(Advanced Micro Devices X86-64|X86-64)'; then
        fail 'Downloaded GE-Proton has the wrong CPU architecture' "The bundled Wine binary in $GE_INSTALL_DIR is not an x86-64 ELF executable." 'Remove that exact GE-Proton release directory and retry; the script will only accept x86_64 assets.'
    fi
    PROTON_BIN="$GE_INSTALL_DIR/proton"
fi
[[ -n "$PROTON_BIN" && -f "$PROTON_BIN" ]] || fail 'Proton executable was not found' 'Neither Steam nor the GE-Proton extraction provided a proton runner.' 'Install Steam Proton or inspect the GE-Proton archive layout.'
PROTON_BIN="$(realpath -- "$PROTON_BIN")"
[[ -x "$PROTON_BIN" ]] || chmod +x "$PROTON_BIN" || fail 'Proton is not executable' "Cannot set execute permission on $PROTON_BIN." 'Check file ownership and permissions.'
if [[ ! -d "$STEAM_CLIENT_DIR" && -d "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam" ]]; then
    STEAM_CLIENT_DIR="$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
fi
mkdir -p "$STEAM_CLIENT_DIR" "$PROTON_PREFIX" "$BIN_DIR" "$DESKTOP_DIR"

log 'Checking Proton can initialize its compatibility prefix'
if ! STEAM_COMPAT_DATA_PATH="$PROTON_PREFIX" STEAM_COMPAT_CLIENT_INSTALL_PATH="$STEAM_CLIENT_DIR" "$PROTON_BIN" run wineboot -u >"$TMP_DIR/proton-init.log" 2>&1; then
    cat "$TMP_DIR/proton-init.log" >&2
    fail 'Proton failed its prefix-initialization test' 'The runner returned an error while executing wineboot -u. The app has not yet replaced the previous installation.' 'Check the Proton log above, graphics drivers, 32-bit libraries, and filesystem permissions. If using standalone GE-Proton, try installing Steam and Proton Experimental.'
fi

log 'Installing the validated base app and registering the URL handler'
# Do not downgrade an existing installation merely because the user reruns this
# bootstrapper with an older installer. A first-time installation still uses
# the supplied installer as the bootstrap payload.
if [[ -d "$APP_DIR" && -f "$APP_DIR/$EXE_REL" && -f "$APP_DIR/resources/app.asar" ]]; then
    printf '    Keeping existing application; not reinstalling the supplied bootstrap version.\n'
    rm -rf -- "$STAGE_DIR"
    STAGE_DIR=''
else
    BACKUP_DIR="$APP_PARENT/joacademy-app.backup.$(date +%Y%m%d-%H%M%S).$$"
    if [[ -e "$APP_DIR" ]]; then mv -- "$APP_DIR" "$BACKUP_DIR"; fi
    if ! mv -- "$STAGE_DIR" "$APP_DIR"; then
        [[ ! -e "$BACKUP_DIR" ]] || mv -- "$BACKUP_DIR" "$APP_DIR"
        fail 'Could not move the validated app into place' 'The final directory move failed.' 'Check permissions and available disk space under ~/.local/share.'
    fi
    STAGE_DIR=''
    # Keep any previous installation as a recoverable backup.
    BACKUP_DIR=''
fi

LAUNCHER="$BIN_DIR/launch-joacademy.sh"
write_launcher() {
    cat > "$LAUNCHER" <<EOF_LAUNCHER
#!/usr/bin/env bash
set -Eeuo pipefail
export STEAM_COMPAT_DATA_PATH=$(printf '%q' "$PROTON_PREFIX")
export STEAM_COMPAT_CLIENT_INSTALL_PATH=$(printf '%q' "$STEAM_CLIENT_DIR")
APP_EXE=$(printf '%q' "$APP_DIR/$EXE_REL")
LOG_FILE="\$HOME/.local/state/joacademy/joacademy-proton.log"
mkdir -p "\$(dirname "\$LOG_FILE")"
exec $(printf '%q' "$PROTON_BIN") run "\$APP_EXE" --disable-gpu "\$@" >>"\$LOG_FILE" 2>&1
EOF_LAUNCHER
    chmod +x "$LAUNCHER"
}
write_launcher

DESKTOP_FILE="$DESKTOP_DIR/joacademy.desktop"
cat > "$DESKTOP_FILE" <<EOF_DESKTOP
[Desktop Entry]
Name=Jo Academy
Comment=Jo Academy desktop viewer
Exec="$LAUNCHER" %u
Type=Application
Terminal=false
MimeType=x-scheme-handler/joacademy-desktop;
Categories=Education;
EOF_DESKTOP
update-desktop-database "$DESKTOP_DIR" || fail 'Desktop database update failed' 'update-desktop-database returned a non-zero status.' 'Check desktop-file-utils installation and ~/.local/share/applications permissions.'
xdg-mime default joacademy.desktop x-scheme-handler/joacademy-desktop || fail 'Could not register joacademy-desktop:// handler' 'xdg-mime could not set the default handler.' 'Check that your desktop session supports XDG MIME associations.'

log 'Launching Jo Academy so its own updater can download the current Windows build'
[[ -t 0 ]] || fail 'Interactive update step requires a terminal' 'The updater must be allowed to run interactively, and the script needs to wait for its window to close.' 'Run ./run.sh from a terminal session.'
UPDATER_TEMP_DIR="$PROTON_PREFIX/pfx/drive_c/users/steamuser/AppData/Local/Temp"
mkdir -p "$UPDATER_TEMP_DIR" "$HOME/.local/state/joacademy"
UPDATE_MARKER="$TMP_DIR/update-start.marker"
touch "$UPDATE_MARKER"
printf '\nJo Academy will now open through Proton. Let its update check finish.\n'
printf 'If it downloads an update, it may close itself at 100%%; that is expected.\n'
printf 'If it opens the normal help menu without updating, close the app to continue.\n\n'
read -r -p 'Press Enter to launch Jo Academy: ' _
LOG_FILE="$HOME/.local/state/joacademy/joacademy-proton.log"
if env STEAM_COMPAT_DATA_PATH="$PROTON_PREFIX" STEAM_COMPAT_CLIENT_INSTALL_PATH="$STEAM_CLIENT_DIR" \
    "$PROTON_BIN" run "$APP_DIR/$EXE_REL" --disable-gpu >>"$LOG_FILE" 2>&1; then
    APP_EXIT_STATUS=0
else
    APP_EXIT_STATUS=$?
fi
printf 'Jo Academy process exited with status %s. Checking for a newly downloaded installer.\n' "$APP_EXIT_STATUS"

UPDATE_INSTALLER=''
for candidate in "$UPDATER_TEMP_DIR"/joacademy-Setup-*.exe; do
    [[ -f "$candidate" && "$candidate" -nt "$UPDATE_MARKER" ]] || continue
    if [[ -z "$UPDATE_INSTALLER" || "$candidate" -nt "$UPDATE_INSTALLER" ]]; then
        UPDATE_INSTALLER="$candidate"
    fi
done

if [[ -z "$UPDATE_INSTALLER" ]]; then
    printf '\n[NO NEW UPDATE DETECTED] No Jo Academy installer newer than this launch was found.\n'
    printf 'The existing application has been left untouched. This can mean the app is already current,\n'
    printf 'the updater did not download an installer, or the app was closed before the update finished.\n'
    printf 'Proton log: %s\n' "$LOG_FILE"
    printf 'If you expected an update, inspect the log and rerun after confirming the app can check for updates.\n'
else
    printf 'Downloaded installer: %s\n' "$UPDATE_INSTALLER"
    UPDATE_LIST="$TMP_DIR/update-archive-list.txt"
    if ! "$SEVENZIP" l "$UPDATE_INSTALLER" >"$UPDATE_LIST" 2>&1 || ! grep -Eiq 'app-64\.7z' "$UPDATE_LIST"; then
        fail 'The updater download is not a valid Jo Academy installer' 'The newly downloaded file could not be listed or did not contain app-64.7z.' 'Keep the current application unchanged, inspect the updater download, and retry.'
    fi
    if ! "$SEVENZIP" t "$UPDATE_INSTALLER" >"$TMP_DIR/update-test.log" 2>&1; then
        cat "$TMP_DIR/update-test.log" >&2
        fail 'The downloaded update installer failed archive validation' '7-Zip reported a corrupt or incomplete NSIS archive.' 'The current application was not replaced. Retry the update with a stable network connection.'
    fi

    log 'Extracting and validating the updater-delivered application'
    mkdir -p "$TMP_DIR/update-outer"
    if ! "$SEVENZIP" x "$UPDATE_INSTALLER" "-o$TMP_DIR/update-outer" -y >"$TMP_DIR/update-outer.log" 2>&1; then
        cat "$TMP_DIR/update-outer.log" >&2
        fail 'Could not extract the updater-delivered installer' '7-Zip failed while extracting its outer NSIS archive.' 'The installed app was not replaced; inspect disk space and retry.'
    fi
    UPDATE_INNER_7Z="$(find "$TMP_DIR/update-outer" -type f -name app-64.7z -print -quit)"
    [[ -n "$UPDATE_INNER_7Z" ]] || fail 'The updater installer did not yield app-64.7z' 'The archive listing and extracted contents did not match.' 'The installed app was not replaced; inspect the downloaded installer.'
    "$SEVENZIP" t "$UPDATE_INNER_7Z" >"$TMP_DIR/update-inner-test.log" 2>&1 || {
        cat "$TMP_DIR/update-inner-test.log" >&2
        fail 'The downloaded application payload is corrupt' '7-Zip could not validate the nested app-64.7z archive.' 'The installed app was not replaced; retry the update download.'
    }

    UPDATE_STAGE_DIR="$APP_PARENT/joacademy-app.update-new.$$"
    STAGE_DIR="$UPDATE_STAGE_DIR"
    mkdir -p "$UPDATE_STAGE_DIR"
    if ! "$SEVENZIP" x "$UPDATE_INNER_7Z" "-o$UPDATE_STAGE_DIR" -y >"$TMP_DIR/update-inner-extract.log" 2>&1; then
        cat "$TMP_DIR/update-inner-extract.log" >&2
        fail 'Could not extract the updated application files' '7-Zip failed while unpacking app-64.7z.' 'The installed app was not replaced; check free disk space and retry.'
    fi
    UPDATE_EXE_PATH="$(find "$UPDATE_STAGE_DIR" -type f -iname 'Jo Academy.exe' -print -quit)"
    UPDATE_ASAR_PATH="$(find "$UPDATE_STAGE_DIR" -type f -path '*/resources/app.asar' -print -quit)"
    [[ -n "$UPDATE_EXE_PATH" && -n "$UPDATE_ASAR_PATH" ]] || fail 'The updated payload has an unexpected layout' 'Jo Academy.exe and resources/app.asar were not both found.' 'The installed app was not replaced; report the new installer layout.'
    if ! strings "$UPDATE_ASAR_PATH" | grep -F 'joacademy-desktop://' >/dev/null; then
        fail 'The updated app does not contain the expected deep-link scheme' 'The app.asar did not contain joacademy-desktop://.' 'The installed app was not replaced; inspect the new app version before changing the protocol handler.'
    fi
    UPDATE_EXE_REL="${UPDATE_EXE_PATH#"$UPDATE_STAGE_DIR"/}"
    [[ "$UPDATE_EXE_REL" == "$EXE_REL" ]] || fail 'The updated application executable moved to a different path' "Bootstrap path: $EXE_REL; update path: $UPDATE_EXE_REL." 'The installed app was not replaced; update the launcher logic to match the new application layout.'

    log 'Replacing the old app with the validated updater payload'
    BACKUP_DIR="$APP_PARENT/joacademy-app.pre-update.$(date +%Y%m%d-%H%M%S).$$"
    mv -- "$APP_DIR" "$BACKUP_DIR"
    if ! mv -- "$UPDATE_STAGE_DIR" "$APP_DIR"; then
        fail 'Could not install the validated update' 'Moving the extracted update into place failed.' 'The script will attempt to restore the previous app automatically; check permissions and disk space.'
    fi
    STAGE_DIR=''
    BACKUP_DIR=''
    EXE_REL="$UPDATE_EXE_REL"
    write_launcher
    printf '\n[SUCCESS] Jo Academy updated using the installer downloaded by its own updater.\n'
    printf 'Updated launcher: %s\n' "$LAUNCHER"
    printf 'Proton log: %s\n' "$LOG_FILE"
    printf 'The previous application is retained in: %s\n' "$(find "$APP_PARENT" -maxdepth 1 -type d -name 'joacademy-app.pre-update.*' -printf '%T@ %p\n' | sort -nr | head -n 1 | cut -d' ' -f2-)"
fi

printf '\n============================================================\n'
printf '[DONE] Jo Academy setup/update workflow finished.\n'
printf 'Launcher: %s\n' "$LAUNCHER"
printf 'Log:      %s/.local/state/joacademy/joacademy-proton.log\n' "$HOME"
printf '\nProtected lesson playback and DRM compatibility are not yet guaranteed.\n'
printf 'Test normal launch first, then test a lesson deep link from the website.\n'
printf '============================================================\n'
