# Jo Academy for Linux (community compatibility project)

Run the official **Windows Jo Academy desktop viewer** on 64-bit Linux using Valve Proton or GE-Proton. This project is an unofficial compatibility wrapper; it does not contain, modify, or redistribute Jo Academy's proprietary application.

> **Current status:** the bootstrap + self-updater workflow has been tested successfully on Linux Mint in a clean VM and on a previously used test VM. The app can be installed and updated from the installer downloaded by Jo Academy itself. Protected lesson playback, DRM/media compatibility, and every browser-to-app lesson handoff have **not** yet been confirmed across systems.

## Contents

- [What it does](#what-it-does)
- [Quick setup](#quick-setup)
- [What happens during setup and updates](#what-happens-during-setup-and-updates)
- [Requirements and dependencies](#requirements-and-dependencies)
- [Command-line arguments and environment variables](#command-line-arguments-and-environment-variables)
- [Launching Jo Academy](#launching-jo-academy)
- [Window decoration / title bar](#window-decoration--title-bar)
- [Troubleshooting](#troubleshooting)
- [Files and backups](#files-and-backups)
- [Security and compatibility notes](#security-and-compatibility-notes)
- [Uninstalling](#uninstalling)

## What it does

Jo Academy provides a Windows Electron desktop viewer. On Linux, this project:

1. Checks for the official Windows installer and extracts its 64-bit application payload with 7-Zip.
2. Finds a compatible Proton installation, or downloads the matching x86-64 GE-Proton release and verifies its SHA-512 checksum.
3. Initializes a dedicated Proton prefix for Jo Academy.
4. Installs the app without overwriting an existing valid installation with an older bootstrap installer.
5. Registers the `joacademy-desktop://` URL scheme with the Linux desktop.
6. Launches Jo Academy so its own updater can check for and download the current Windows installer.
7. If a new installer was downloaded, validates it, extracts its `app-64.7z` payload, validates the app layout and protocol scheme, then safely replaces the installed app while retaining the previous version as a backup.

The script does not run the Windows NSIS installer through Proton. It extracts the application payload directly. The updater is allowed to download its normal installer, but Linux performs the final extraction and replacement.

## Quick setup

### 1. Get the project

```bash
git clone https://github.com/adnangamer355/joacademy-linux.git
cd joacademy-linux
```

### 2. Download the Windows installer

Download the **Windows `.exe`** from the [official Jo Academy Windows desktop app page](https://www.joacademy.com/download-desktop-app/windows). Do not download the macOS `.dmg`.

Place the `.exe` in the repository's `installers/` directory:

```text
joacademy-linux/
├── installers/
│   └── joacademy-Setup-x.y.z.exe
├── run.sh
└── README.md
```

The script also searches its own directory, the current working directory, and `~/Downloads`. If more than one matching installer exists in a search directory, it selects the highest version-like filename. You can avoid ambiguity by passing the exact file path as the first argument (see below).

### 3. Run the setup script

```bash
chmod +x run.sh
./run.sh
```

Or provide the exact Windows installer path:

```bash
./run.sh "$HOME/Downloads/joacademy-Setup-x.y.z.exe"
```

Run this from a terminal. If dependencies are missing, the script displays the proposed package transaction and lets the package manager ask for confirmation. It does **not** automatically accept package installation.

### 4. Let Jo Academy check for updates

The script opens Jo Academy through Proton and waits for it to close. Let the app's update check finish. If the updater downloads an update, it may close itself when the progress reaches 100%; that is expected. The script then checks the downloaded installer and applies its 64-bit payload.

If Jo Academy opens its normal help menu without downloading an update, close the app normally so the script can continue. If no new installer was downloaded, the existing app is left in place.

When the script reports `[DONE]`, launch Jo Academy from the application menu or use the launcher command below.

## What happens during setup and updates

### Fresh installation

The Windows installer supplied by the user is only the bootstrap source. The script verifies that it is a readable NSIS archive containing `app-64.7z`, extracts that archive to a temporary staging directory, and checks for `Jo Academy.exe`, `resources/app.asar`, and the `joacademy-desktop://` protocol string before installing it.

### Updating

The script creates a marker immediately before launching Jo Academy. After the app exits, it looks in the Proton prefix's Windows temporary directory for a newly modified `joacademy-Setup-*.exe`. It then:

- lists and tests the outer installer archive;
- checks for `$PLUGINSDIR/app-64.7z`;
- extracts and tests the nested 64-bit archive;
- checks the expected executable, ASAR bundle, protocol string, and executable-relative path;
- moves the current app to a timestamped backup;
- moves the validated update into place; and
- rewrites the launcher to point at the installed executable.

If validation fails, the script stops instead of replacing the current app. If the update is not detected, the current app is left untouched. A backup is retained after a successful replacement; the script does not automatically delete old backups.

## Requirements and dependencies

- 64-bit (`x86_64`) Linux.
- Bash and an interactive terminal.
- Internet access for the official installer and, if needed, GE-Proton download.
- 7-Zip (`7z` or `7zz`), Git, curl, Python 3, tar, XDG MIME utilities, desktop-file-utils, binutils, and common command-line utilities.
- 32-bit glibc, FreeType, and Fontconfig compatibility libraries for Proton.
- Either a usable Steam Proton installation or the ability to download GE-Proton.

The script supports APT, pacman, DNF, and Zypper for dependency installation. It prints the package names before invoking the package manager. Package managers are called without automatic confirmation options.

**Arch Linux warning:** the script uses `pacman -Syu --needed`. Arch does not support partial upgrades, so this can synchronize repositories and upgrade the system as well as install the prerequisites. Review the full transaction carefully and answer no if you do not want to proceed.

If the package manager is not supported, install the required tools and 32-bit runtime libraries manually, then rerun the script.

## Command-line arguments and environment variables

### `run.sh`

There are currently **no named command-line flags** for `run.sh`. It accepts one optional positional argument:

| Invocation | Meaning |
|---|---|
| `./run.sh` | Search the configured installer folder, project folder, current directory, and `~/Downloads`. |
| `./run.sh /path/to/installer.exe` | Use the specified Windows installer. |

The optional environment variable `JOACADEMY_INSTALLER_DIR` overrides the default `installers/` directory:

```bash
JOACADEMY_INSTALLER_DIR="$HOME/Downloads/joacademy-installers" ./run.sh
```

### Installed launcher

`~/.local/bin/launch-joacademy.sh` starts the installed Windows executable through Proton. It always supplies `--disable-gpu` for the current tested compatibility configuration and forwards any additional arguments to the Windows application:

```bash
~/.local/bin/launch-joacademy.sh
```

The Linux desktop's `joacademy-desktop://` handler invokes this launcher with the URL received from the browser. The launcher forwards that URL to Jo Academy; it does not create lesson tokens.

The launcher sets these Proton environment variables internally:

- `STEAM_COMPAT_DATA_PATH` — the dedicated Jo Academy Proton prefix (`~/.proton-joacademy`).
- `STEAM_COMPAT_CLIENT_INSTALL_PATH` — the Steam client directory used by the selected Proton runner.

`--disable-gpu` is an application argument, not a `run.sh` flag. It is kept because it is part of the currently tested launcher configuration. Do not remove it unless testing on the target machine demonstrates that hardware acceleration works correctly.

## Launching Jo Academy

After setup, use either:

```bash
~/.local/bin/launch-joacademy.sh
```

or the **Jo Academy** entry in your desktop application menu.

The intended lesson handoff is:

1. Sign in to Jo Academy in a browser and open a class/lesson.
2. For a protected lesson, the website may offer to open `joacademy-desktop://...` in the desktop app.
3. The Linux desktop routes that URL to the registered launcher.
4. The launcher passes the URL to the Windows Electron app through Proton.
5. Jo Academy handles the URL and its one-time lesson token.

This describes the intended handoff. It does not establish that every browser, website flow, token, DRM component, or protected stream works on Linux.

## Window decoration / title bar

The title bar is rendered by the Windows compatibility layer or the Linux window manager depending on the app's window style and Wine configuration. Proton does not provide one universal environment flag that turns an old-looking Wine title bar into a native Linux title bar.

For a test, open Wine configuration using the **same Proton executable and prefix used by the launcher**:

```bash
STEAM_COMPAT_DATA_PATH="$HOME/.proton-joacademy" \
STEAM_COMPAT_CLIENT_INSTALL_PATH="$HOME/.local/share/Steam" \
"/path/to/the/proton" run winecfg
```

Find the **Graphics** tab and check these options:

- **Allow the window manager to decorate the windows**
- **Allow the window manager to control the windows**

Apply the settings, close Wine configuration, and restart Jo Academy. These correspond to Wine's `Decorated` and `Managed` settings. If both are already enabled and the title bar remains old-looking, the application may be drawing its own frame, or the selected Proton/Wine window driver may be responsible. Do not set `PROTON_NO_WM_DECORATION=1` for this purpose: that option disables decorations.

The project does not force these settings automatically because the result has not yet been verified on the supported desktop environments. A title-bar change should be tested before becoming part of the default setup.

## Troubleshooting

### The script says no installer was found

- Make sure you downloaded the Windows `.exe`, not the macOS `.dmg`.
- Put it in `installers/`, or pass its full path to `./run.sh`.
- Make sure the file is fully downloaded.

### The package manager asks to install dependencies

Read the complete transaction before accepting it. On Arch, pay particular attention to the full system upgrade caused by `-Syu`. If you decline, install the dependencies yourself and rerun the script.

### Proton cannot initialize its prefix

- Confirm that the system is x86-64.
- Check that 32-bit compatibility libraries are installed.
- Check the terminal error output and the Proton log.
- If Steam is installed, make sure a Proton version is installed through Steam. Otherwise, the script can fetch a matching x86-64 GE-Proton build when its release assets and checksum are available.

### Jo Academy closes after the updater reaches 100%

That behavior is expected for the tested update path. The script should detect the new installer in the Proton prefix's Windows temporary directory and apply it. If it reports no update, inspect the log and rerun only after confirming the updater completed its download.

### The update was not applied

The script deliberately leaves the current app untouched if it cannot validate the new installer. Check that the downloaded `joacademy-Setup-*.exe` is complete and contains `$PLUGINSDIR/app-64.7z`. Do not manually replace the working app with an unvalidated archive.

### The app opens, but a protected lesson does not play

Installation and ordinary app launch do not prove DRM or media playback compatibility. Check whether the website successfully invokes the `joacademy-desktop://` handler, then collect the app log and the exact browser/app behavior. Do not share lesson tokens, login cookies, or unredacted private credentials.

### Where are the logs?

```text
~/.local/state/joacademy/joacademy-proton.log
```

The application may include sensitive session or account data in diagnostic output. Review and redact logs before sharing them.

## Files and backups

| Path | Purpose |
|---|---|
| `~/.local/share/joacademy-app/` | Installed Windows application files. |
| `~/.local/share/joacademy-proton/` | Standalone GE-Proton download, if the script needed one. |
| `~/.proton-joacademy/` | Dedicated Proton compatibility prefix and Windows temporary update downloads. |
| `~/.local/bin/launch-joacademy.sh` | Application launcher. |
| `~/.local/share/applications/joacademy.desktop` | Desktop entry and URL scheme registration. |
| `~/.local/state/joacademy/joacademy-proton.log` | Application/Proton log. |
| `~/.local/share/joacademy-app.pre-update.*` | Previous app versions retained after successful updates. |

The `installers/` folder is intentionally empty in the repository. Users download the official Windows installer themselves; proprietary installer binaries and private updater credentials must not be committed.

## Security and compatibility notes

- This is an unofficial community project and is not affiliated with or endorsed by Jo Academy, Valve, or GloriousEggroll.
- It does not bypass DRM, authentication, playback restrictions, remote-desktop checks, proxy checks, or website security controls.
- It forwards the lesson URL supplied by the website; it does not generate, store, or share one-time lesson tokens intentionally.
- Do not commit `app-update.yml` if it contains private updater credentials. Rotate any credential that has been exposed. Never publish tokens, cookies, passwords, or private logs.
- The script validates archive structure and selected app files, but this is not a code-signing or publisher-authenticity verification system. Download the installer only from the official Jo Academy page.
- The script currently targets x86-64 Linux and extracts the 64-bit `app-64.7z` payload.
- The project has been tested on Linux Mint VMs for installation and the self-updater handoff. Other distributions and desktop environments need independent testing.

## Uninstalling

Close Jo Academy first. The project does not currently provide an automated uninstaller. To remove the integration, remove the launcher and desktop entry:

```bash
rm -f ~/.local/bin/launch-joacademy.sh
rm -f ~/.local/share/applications/joacademy.desktop
update-desktop-database ~/.local/share/applications 2>/dev/null || true
```

To remove the application and its Proton data as well, delete these directories only if you are sure you no longer need them:

```text
~/.local/share/joacademy-app/
~/.local/share/joacademy-proton/
~/.proton-joacademy/
```

You may also have timestamped `joacademy-app.pre-update.*` backups. Review them before deleting. Do not remove the entire `~/.local/share/Steam` directory; it may contain unrelated Steam data.

## Project

Repository: <https://github.com/adnangamer355/joacademy-linux>

Issues and contributions are welcome. Include your Linux distribution/version, desktop environment/session type (X11 or Wayland), Proton version, exact terminal output, and a redacted log when reporting a problem. Never include account credentials or lesson tokens.
