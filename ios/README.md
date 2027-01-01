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

## One file for any Windows PC: GymTrack-Setup.exe (no Xcode)

Download **GymTrack-Setup.exe** from
https://github.com/rsantiago21/gymtracksantiago/releases/tag/instalador-windows and open it.

- Windows may show "Windows protected your PC" (the file is not signed with a paid
  certificate): tap **More info** and **Run anyway**. Then Windows asks for administrator
  permission once.
- The setup puts "GymTrack para iPhone" in the Start menu, with an uninstaller in
  Settings > Apps. If the PC has no iTunes or Apple Devices, it downloads iTunes from
  apple.com and installs it (installing it means accepting Apple's license).
- In the window, **Preparar todo** gets the rest by itself: WSL (Windows may ask to
  restart once; open GymTrack again after), its own Ubuntu (Ubuntu's official WSL image,
  checked with Ubuntu's SHA256), xtool and the USB bridge. No Ubuntu password, no Xcode.
- **Iniciar sesión**: type the Apple ID and password in the window. If Apple asks for the
  two-step code, a small box asks for it (never saved). "Recordarla" saves the password
  encrypted for that Windows user only (DPAPI), so the automatic renewal can sign in again.
- **The app comes ready from GitHub**: `.github/workflows/iphone-app-lista.yml` builds both
  apps unsigned on a GitHub Mac and publishes them under the `app-iphone` release. The PC
  only signs them with its Apple ID (`xtool install`) and installs them. The window's
  "Compilar en esta PC" option keeps the old way (Xcode + Swift in Ubuntu).
- After the first install the window offers the automatic renewal (every 5 days, PC on,
  iPhone on the same Wi-Fi or on the cable).
- A previous install (the .bat) keeps its settings, saved login and automatic mode: the
  setup installs into the same folder (`%LOCALAPPDATA%\GymTrackInstalador\app`).

### Two PCs, two iPhones, two Apple IDs

- The Apple ID in the window doesn't have to be the iPhone's iCloud account.
- Use a **different Apple ID on each PC** (for example the owner of that iPhone). A free
  Apple ID has one development certificate; when another PC signs with the same Apple ID,
  xtool has to revoke the other PC's certificate (the window asks first), and the apps that
  PC installed can stop opening until it installs again, which revokes this one in turn.
- With a different Apple ID the app gets its own identifier (`XTL-<team>.com.rsantiago21...`
  for the app and the widgets), so it works the same. Each Apple ID: up to 3 such apps per
  iPhone and 10 app IDs per week.
- A new iPhone needs: Trust this computer, **Developer Mode** (Settings > Privacy &
  Security, appears after the first install try), and trusting the developer in Settings >
  General > VPN & Device Management. The window's "iPhone nuevo: pasos" button shows this.

## A second app, from a private repository

In part 4 of the window, **App** has a third choice: another app of yours that lives in a
private GitHub repository. Nothing about it is written here.

1. Tap **Entrar a GitHub**. GitHub shows a code (already copied); approve it in the browser.
   The session stays in this PC's Ubuntu (`gh`, GitHub's own program) and can read and write
   your repositories, so do this only on your own PC. **Salir de GitHub** removes it.
2. The installer looks in your private repositories for one with a release called
   `app-iphone` and a `version.txt` with `nombre=`, `ipa=`, `carpeta=`, `rama=`, `commit=`,
   `fecha=` and `sha256_<ipa>=`.
3. Pick it in **App** and tap **Instalar**.

Each app keeps its own record, and the automatic mode renews both every 5 days.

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
   (option 1: Password). xtool then keeps its own sign-in (a token, until it
   expires), so later installs don't ask again.
   If Ubuntu (WSL) is missing, it installs it first: restart, open Ubuntu
   once to make your user, then open the installer again.
4. **Buscar iPhones**, pick the phone, then **Instalar**. It pulls the latest
   code from GitHub into `~/gymtracksantiago`, builds and installs. The log
   shows each step. The list says **Cable** or **Wi-Fi** for each iPhone.
5. If Apple asks you to sign in again, tap **Iniciar sesión Apple de nuevo**.
   **Crear .ipa para SideStore** puts the `.ipa` on your Desktop.

### Over Wi-Fi (after the first time with the cable)

1. With the cable and Apple Devices open: pick the iPhone › General › turn on
   **Show this iPhone when on Wi‑Fi** › Apply (iTunes: "Sync with this iPhone
   over Wi‑Fi"). Install once by cable.
2. After that, with the iPhone and the PC on the same Wi‑Fi (iPhone unlocked
   or charging), **Buscar iPhones** shows it as **Wi‑Fi** and **Instalar**
   works without the cable. The button **Wi-Fi: primera vez** shows these steps.
3. If it isn't found or the Wi‑Fi install fails, use the cable. It works the
   same way.
4. iTunes or Apple Devices has to be open on Windows for the iPhone to show
   on Wi‑Fi. The installer opens it minimized when it needs it (also in the
   automatic mode, then closes it again if it opened it).

How it works: Apple's service on Windows lists the iPhone on Wi‑Fi; xtool
(`xtool dev run --udid <id> --network`) then talks to the phone straight
from Ubuntu over the network (the relay is only for listing and pairing).

### Automatic: renew and update by itself

Tick **Renovar y actualizar solo, al iniciar Windows** (part 4 of the window).
It adds a Windows task, **GymTrack renovar iPhone**, that starts when you sign
in to Windows, with no window (a small GymTrack icon by the clock, with
*Renovar ahora*, *Abrir instalador* and *Salir*). While the PC is on, it
checks every hour:

- **Renew:** when the last good install is **5 days** old (the free
  signature lasts 7), it installs again. That leaves 2 days of retries.
- **New version:** once a day it checks GitHub. If anything that goes into
  the app changed (web files or `ios/` for GymTrack, `ios-native/` for
  GymTrack nativa), it builds and installs the new version. If nothing changed it
  doesn't build. It installs over the existing app (same bundle ID), so the
  data and sign-in inside the app should stay.
- It uses the iPhone of the last install, by cable or Wi‑Fi, and the app
  picked last in the window. If the phone isn't there, it tries again next
  hour without bothering you.
- It only notifies you when something needs you: the Apple sign-in expired,
  or from day 6 when it still couldn't renew. A failed build never touches
  the app that is already on the iPhone.
- The task runs "with highest privileges" (no admin prompt at each start), so
  it can fix the port 27015 rule by itself if Ubuntu's address changes after
  a restart. It only touches that rule when the address changed.

Untick it to remove the task and its copy of the files completely. Log:
`%LOCALAPPDATA%\GymTrackInstalador\fondo.log`.

### Remember the Apple ID password (optional)

Only for the **separate** Apple ID. Tick **Recordar la contraseña**, type it
in the window and tap **Guardar**. Then, when the Apple sign-in expires, the
installer signs in again by itself: **one try only**, so the account doesn't
get locked. If Apple asks for the 2‑step code or refuses, it stops and tells
you; you type the code yourself in **Iniciar sesión Apple de nuevo**.
**Olvidarla** deletes it.

### It updates itself

Each time the window opens (and once a day in the automatic mode) it checks
GitHub, `main` branch of this repo, for a newer `ios/windows`. If there is
one, it downloads the three files over https to a temporary folder, checks
them, swaps them (keeping a backup until the swap is done) and opens again.
If the download fails or a file looks wrong, it keeps the version that
worked. It never updates during an install. Settings, the saved password and
the automatic task stay as they are. `version.txt` beside the files says
which version is there.

### What is stored, and where

All in `%LOCALAPPDATA%\GymTrackInstalador\` on your PC:

- `ajustes.json`: path of the Xcode .xip, Apple ID **email**, Ubuntu user
  name, app picked (GymTrack or GymTrack nativa). No passwords.
- `estado.json`: date, version (commit) and iPhone of the last install.
- `apple-id.dat`: only if you saved it, the Apple ID password, **encrypted
  with Windows DPAPI for your Windows user** (only your user on this PC can
  read it). Never in plain text, the log, the repo or the window's output.
  It goes to xtool through its standard input, not as a command argument.
- `app\`: copy of the installer files for the automatic task.
- `ultima-instalacion.log`: the full output of the last install (send it if
  something fails). `fondo.log`: what the automatic mode did, and any error
  of the window with the script line where it happened.
- In Ubuntu, xtool keeps its own sign-in token.

Never stored: the Ubuntu (sudo) password and the 2‑step codes.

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
`bash gymtrack.sh check|setup|devices|install|ipa|changed|authstatus`).

> Not tested yet on a real PC: Wi‑Fi installs through Apple's Windows
> service, the automatic task, the toast messages and the password sign-in.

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
  `GYMTRACK_UDID=<id> GYMTRACK_CONN=usb|network ./run.sh` installs on that iPhone, by cable or Wi‑Fi.
- `windows/`: the Windows installer window (see the top of this file).
