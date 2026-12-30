# GymTrack iPhone app (xtool)

This folder is a real iPhone app for GymTrack. It is a Swift "shell":

- It opens the GymTrack web app **from inside the phone** (a copy of the web
  files goes into the app), so it opens fast, even with no signal.
- It adds things that only a real app can do:
  - **Lock screen alerts** (rest over, apnea) as normal iPhone notifications.
    No server, no Supabase setup, and they **do not stop your music**.
  - **Beeps and voice** that make the music **go down a little** while they
    play, then go back up. The music never pauses.
  - **Apple Health**: the "Enviar a Salud" button writes protein and calories
    straight into Health. No Shortcut needed.
  - **Screen stays on** during a workout (if "keep awake" is on).

The web app on Vercel does not change. Vercel ignores this folder (see
`.vercelignore`).

> Important: the app has its **own copy** of the web files. When the web app
> changes, build and install the app again (`./run.sh`) to get the changes.

---

## Easiest way on Windows: the installer window (`ios/windows`)

`ios/windows/GymTrack-Instalar.bat` opens a small window that does the
steps below for you: it checks what is missing, installs it, sets up the USB
link, lists the connected iPhones and installs GymTrack on the one you pick.

> Not tested on a real PC yet. If a step fails, the window shows the error
> and the manual steps below still work.

**Get the files on Windows:** on GitHub, Code › Download ZIP, unzip, and open
`ios\windows`. (If you already have the repo in Ubuntu, you can also open
`\\wsl$\Ubuntu\home\<your user>\gymtracksantiago\ios\windows` in File Explorer.)
If Windows blocks the file: right‑click › Properties › Unblock.

1. Install **Apple Devices** (Microsoft Store) or iTunes, open it, plug in
   the iPhone and tap **Trust** on the phone.
2. Double‑click **GymTrack-Instalar.bat** and say Yes to the admin prompt.
3. **Preparar todo** (once): pick your `Xcode_27.1.xip` with *Buscar...*.
   A black Ubuntu window opens. There **you type** your Ubuntu (sudo)
   password and, in `xtool setup`, your second Apple ID, password and code
   (option 1: Password). The window never sees or saves them. It only
   remembers the .xip path, the Apple ID email (to copy and paste) and the
   Ubuntu user name, in `%LOCALAPPDATA%\GymTrackInstalador\ajustes.json`.
   If Ubuntu (WSL) is missing, it installs it first: restart, open Ubuntu
   once to make your user, then open the installer again.
4. **Buscar iPhones**, pick the phone, then **Instalar**. It pulls the latest
   code from GitHub into `~/gymtracksantiago`, builds and installs. The log
   shows each step.
5. Every 7 days: plug in the phone, open the window and tap **Instalar**
   again. If Apple asks you to sign in again, tap **Iniciar sesión Apple de
   nuevo**. **Crear .ipa para SideStore** puts `GymTrack.ipa` on your Desktop.

What it changes on Windows: a `netsh interface portproxy` rule that sends
port 27015 on the Windows address that Ubuntu sees to Apple's service on
`127.0.0.1:27015` (the fix from xtool issue #19), and a firewall rule named
"GymTrack iPhone (WSL, puerto 27015)" for that address only. In Ubuntu it adds
`USBMUXD_SOCKET_ADDRESS` to `~/.bashrc`, so `./run.sh` by hand also works.
With WSL "mirrored" networking no port rule is needed. To undo, in admin
PowerShell:

```powershell
netsh interface portproxy reset
Remove-NetFirewallRule -DisplayName "GymTrack iPhone (WSL, puerto 27015)"
```

(`portproxy reset` removes **all** port rules; if you have others, delete
only the 27015 one with `netsh interface portproxy delete v4tov4 listenport=27015 listenaddress=<ip>`.)

Files: `GymTrack-Instalar.bat` (opens the window), `GymTrackInstalador.ps1`
(the window), `gymtrack.sh` (the Ubuntu part; also runs by hand:
`bash gymtrack.sh check|setup|devices|install|ipa`).

---

## Setup on Windows (WSL)

You need: Windows with WSL (Ubuntu), a USB cable for the iPhone, and an
Apple ID. **Make a second Apple ID just for this.** xtool's "Password"
login uses private Apple APIs, so keep your main Apple ID out of it.

Every command below runs in the **Ubuntu (WSL) terminal**, unless it says
**PowerShell**.

### 1. Install Swift (6.4 or newer)

Follow <https://swift.org/install/linux> (pick your Ubuntu version). With
swiftly it is usually:

```bash
sudo apt-get update
sudo apt-get install -y curl git libfuse2t64 || sudo apt-get install -y curl git libfuse2
curl -O "https://download.swift.org/swiftly/linux/swiftly-$(uname -m).tar.gz"
tar zxf "swiftly-$(uname -m).tar.gz"
./swiftly init --quiet-shell-followup
. "${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/env.sh"
hash -r
swift --version     # should say 6.4 or newer
```

(`libfuse2` lets the xtool AppImage run.)

### 2. Install the iPhone USB tools

```bash
sudo apt-get install -y usbmuxd libimobiledevice-utils
```

### 3. Connect the iPhone to WSL (USB)

WSL cannot see USB devices by itself. Use **usbipd-win**:

1. **PowerShell (as admin):** `winget install usbipd`
2. Plug in the iPhone, unlock it.
3. **PowerShell (as admin):** `usbipd list` and find the line "Apple Mobile
   Device" (or "iPhone"). Note its BUSID, for example `2-3`.
4. **PowerShell (as admin):**
   `usbipd bind --busid 2-3` (only the first time), then
   `usbipd attach --wsl --busid 2-3` (every time you plug the phone in).
5. **Ubuntu:** start the USB service and check the phone:

```bash
sudo usbmuxd          # starts in the background
ideviceinfo | head    # should show DeviceName: ...
```

If the iPhone asks **"Trust This Computer?"**, tap **Trust** and type your
passcode. If xtool later shows `AFCClient.Error.muxError`, see the note in
xtool's Linux/Windows guide (it links a fix that uses the Apple software on
Windows instead of usbipd).

### 4. Download Xcode (needed only for its iOS files)

In your Windows browser, sign in with your Apple ID at
<https://developer.apple.com/download/all/?q=Xcode> and download the Xcode
version that xtool's guide asks for (today: **Xcode 27.1**, the `.xip` file,
many GB). Then copy it into Ubuntu:

```bash
cp /mnt/c/Users/$WINDOWS_USER/Downloads/Xcode_27.1.xip ~/
```

(Change `$WINDOWS_USER` to your Windows user folder name.)

### 5. Install xtool

```bash
curl -fL "https://github.com/xtool-org/xtool/releases/latest/download/xtool-$(uname -m).AppImage" -o xtool
chmod +x xtool
sudo mv xtool /usr/local/bin/
xtool --help
```

### 6. xtool setup (you type the Apple ID yourself)

```bash
xtool setup
```

- Login mode: choose **1: Password** (works with a free Apple ID).
- Type the email and password of your **second Apple ID**, then the
  2‑factor code.
- "Path to Xcode.xip": type `~/Xcode_27.1.xip`. This takes a while.
- Check: `swift sdk list` should show `darwin`.

### 7. Build and install GymTrack

```bash
git clone https://github.com/rsantiago21/gymtracksantiago
cd gymtracksantiago/ios
./run.sh
```

`run.sh` copies the web files into the app, builds it, signs it with your
Apple ID and installs it on the iPhone (phone on USB, attached as in step 3).

The first time, on the iPhone:

- If it asks for **Developer Mode**: Settings › Privacy & Security ›
  Developer Mode › On, restart, then run `./run.sh` again.
- If the app does not open: Settings › General › VPN & Device Management ›
  your Apple ID › **Trust**.
- Open GymTrack, sign in again (it is a new app, so it has its own login).
  Allow **notifications** when it asks (first rest timer) and **Health**
  when you tap "Enviar a Salud".

If xtool says the bundle ID is taken, change `bundleID` in `xtool.yml`
(for example `com.yourname.gymtrack`) and run again.

---

## Keep it working: 7 days and SideStore

With a free Apple ID, Apple lets the app work for **7 days**. Then it stops
opening until it is signed again. Two ways:

**A. Simple:** once a week, plug in the phone and run `./run.sh` again
(step 3 attach + step 7). Your data stays.

**B. SideStore (no cable):** SideStore re-signs the app over Wi‑Fi before
the 7 days end.

1. Install SideStore on the iPhone with their Windows guide:
   <https://sidestore.io> (Docs › Installation). Use the **same second
   Apple ID**. It needs a "pairing file" and their small VPN app; the guide
   shows each step.
2. Make the app file: `cd gymtracksantiago/ios && ./run.sh ipa`. The file is
   `ios/xtool/GymTrack.ipa`.
3. Put `GymTrack.ipa` on the phone (for example iCloud Drive from Windows,
   then the Files app).
4. In SideStore: **My Apps › +** and pick `GymTrack.ipa`.
5. Open SideStore every few days on Wi‑Fi (with its VPN on) so it refreshes.

Notes:
- A free Apple ID can have **3 apps** signed at a time (SideStore is one).
- If SideStore installs GymTrack with a different ID than xtool did, it is
  a separate app with its own login and its own phone-only data (food log).
  Workouts come back after you sign in, because they are in Supabase.

---

## What is not tested yet

- Nothing here was built or run on a real iPhone yet. The GitHub check
  (`.github/workflows/ios-build.yml`) only proves the Swift code compiles.
- The Supabase library still loads from the internet (esm.sh) the first
  time the app opens. After that the phone should keep it.
- The status bar text is white. With the light theme it may be hard to see.

## Files

- `Package.swift`, `xtool.yml`: the project (xtool reads these).
- `Info.plist`, `GymTrack.entitlements`: app name, Health permission texts.
- `Sources/GymTrack/`:
  - `WebAppView.swift`: the web view, links, alerts.
  - `AppSchemeHandler.swift`: serves the web files as `gymtrack://app/...`.
  - `NativeBridge.swift`: messages from the web (`js/core/native.js`).
  - `Notifications.swift`: lock screen alerts.
  - `CueAudio.swift`: beeps and voice that lower the music.
  - `Health.swift`: Apple Health.
- `scripts/copy-web.sh`: copies the web app into `ios/Web` (not saved in git).
- `run.sh`: copy + build + install (`./run.sh`) or make the `.ipa` (`./run.sh ipa`).
  `GYMTRACK_UDID=<id> ./run.sh` installs on that iPhone, if your xtool has `--udid`.
- `windows/`: the Windows installer window (see the top of this file).
