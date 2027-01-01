#!/usr/bin/env bash
# GymTrack para iPhone: la parte que corre dentro de Ubuntu (WSL).
# La usa GymTrackInstalador.ps1 (la ventana de Windows). También se puede
# correr a mano:  bash gymtrack.sh <acción>
#
# Acciones:
#   check            revisa qué falta (Swift, xtool, archivos de iOS, código, puente USB)
#   setup [xip]      instala lo que falta (ventana visible: vos escribís la contraseña
#                    de Ubuntu y el Apple ID; este script no guarda ni escribe ninguno)
#   appleid          vuelve a correr "xtool setup" para iniciar sesión con el Apple ID
#   devices          lista los iPhones conectados por cable (USB) y por Wi-Fi
#   install [udid] [app] [usb|network]   baja lo último de GitHub, compila e instala
#   changed [app] [commit]   ¿cambió algo de esa app en GitHub desde ese commit?
#   authstatus       ¿xtool tiene la sesión de Apple guardada?
#   relogin <correo> vuelve a iniciar sesión en xtool; la contraseña llega por la
#                    entrada estándar (nunca como argumento) y no se muestra ni se guarda acá
#   ipa [carpeta] [app]    crea el .ipa (SideStore) y lo copia a esa carpeta de Windows
#
# Modo "app lista" (sin Xcode, sin Swift): GitHub arma la app en una Mac y esta PC
# solo la firma con el Apple ID y la instala.
#   lcheck           revisa xtool, la sesión de Apple y el puente
#   lsetup           baja xtool (sin sudo, en ~/.gymtrack-instalador/xtool)
#   login <correo>   inicia sesión: la contraseña llega por la entrada estándar y, si
#                    Apple pide el código de 2 pasos, también (la ventana lo pregunta)
#   ldevices         lista los iPhones (con xtool, sin paquetes de Ubuntu)
#   linstall [udid] [app] [usb|network]   baja la app lista de GitHub, la firma e instala
#   llatest          ¿qué versión lista hay en GitHub? (LATEST|commit|fecha)
#
#   cancelar <marca> corta la tarea que arrancó la ventana con esa marca
#
#   pcheck           ¿hay sesión de GitHub en esta PC y cuál es la app privada?
#   psetup           baja el programa oficial de GitHub (gh), en ~/.gymtrack-instalador/gh
#   plogin           inicia sesión en GitHub con un código (lo aprobás en el navegador)
#   pfind            busca tu app privada entre tus repositorios
#   plogout          cierra la sesión de GitHub en esta PC
#
# [app]: "web" (GymTrack con la web adentro, carpeta ios/, por defecto),
#        "nativo" (GymTrack nativa, todo nativo, carpeta ios-native/) o
#        "privada" (otra app tuya, de un repositorio privado: acá no hay nada escrito
#        sobre ella; se reconoce porque ese repositorio tiene una página "app-iphone"
#        en Releases con un version.txt que dice nombre=, ipa=, carpeta= y rama=).
set -uo pipefail

REPO_URL="https://github.com/rsantiago21/gymtracksantiago"
REPO_DIR="$HOME/gymtracksantiago"
MIN_SWIFT="6.4"
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

# Apps ya armadas por GitHub (.github/workflows/iphone-app-lista.yml).
LISTO_URL="https://github.com/rsantiago21/gymtracksantiago/releases/download/app-iphone"
XT_DIR="$HOME/.gymtrack-instalador/xtool"

# La app privada: programa de GitHub, qué repositorio es y los datos de su version.txt.
GH_DIR="$HOME/.gymtrack-instalador/gh"
PRIV="$HOME/.gymtrack-instalador/privada"

say()  { printf '%s\n' "$*"; }
fail() { say "ERROR: $*"; exit 1; }

load_swift() {
  local env="${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/env.sh"
  # shellcheck disable=SC1090
  [ -f "$env" ] && . "$env"
  hash -r
}
swift_ver() { swift --version 2>/dev/null | grep -oE 'Swift version [0-9][0-9.]*' | head -1 | awk '{print $3}'; }
swift_ok() {
  local v; v="$(swift_ver)"
  [ -n "$v" ] && [ "$(printf '%s\n%s\n' "$MIN_SWIFT" "$v" | sort -V | head -1)" = "$MIN_SWIFT" ]
}
sdk_ok() { swift sdk list 2>/dev/null | grep -qi darwin; }

# El servicio de Apple de Windows (Apple Devices / iTunes) escucha en el puerto 27015.
# Con la red "mirrored" de WSL se llega por 127.0.0.1; si no, por la IP de Windows
# (el puente que arma la ventana con netsh portproxy). Ver xtool issue #19.
port_open() { timeout 2 bash -c "exec 3<>/dev/tcp/$1/27015" 2>/dev/null; }
win_host()  { ip route show default 2>/dev/null | awk '{print $3; exit}'; }
usbmux_env() {
  if port_open 127.0.0.1; then export USBMUXD_SOCKET_ADDRESS=127.0.0.1:27015; return 0; fi
  local h; h="$(win_host)"
  if [ -n "$h" ] && port_open "$h"; then export USBMUXD_SOCKET_ADDRESS="$h:27015"; return 0; fi
  return 1
}

# xtool: el de Ubuntu si ya está (instalación con Xcode), si no el que baja "lsetup"
# (desarmado, así no necesita libfuse ni sudo).
xt() {
  if command -v xtool >/dev/null 2>&1; then xtool "$@"
  elif [ -x "$XT_DIR/squashfs-root/AppRun" ]; then "$XT_DIR/squashfs-root/AppRun" "$@"
  else say "ERROR: Falta xtool. Tocá Preparar todo."; return 127; fi
}
xt_ok() { command -v xtool >/dev/null 2>&1 || [ -x "$XT_DIR/squashfs-root/AppRun" ]; }
xt_bin() { if command -v xtool >/dev/null 2>&1; then command -v xtool; else echo "$XT_DIR/squashfs-root/AppRun"; fi; }
auth_line() { if xt auth status 2>/dev/null | grep -q '^Logged in'; then say "AUTH|si"; else say "AUTH|no"; fi; }

# ---------- App privada (repositorio privado, con tu sesión de GitHub) ------------
ghx() {
  if [ -x "$GH_DIR/bin/gh" ]; then "$GH_DIR/bin/gh" "$@"
  elif command -v gh >/dev/null 2>&1; then gh "$@"
  else say "ERROR: Falta entrar a GitHub."; return 127; fi
}
gh_ok()     { ghx auth token >/dev/null 2>&1; }
priv_repo() { cat "$PRIV/repo" 2>/dev/null; }
priv_dato() { sed -n "s/^$1=//p" "$PRIV/version.txt" 2>/dev/null | tr -d '\r' | head -1; }
# Lo que dice version.txt se usa en rutas: solo se aceptan nombres simples.
priv_sano() {
  [[ "$(priv_dato ipa)" =~ ^[A-Za-z0-9._-]+\.ipa$ ]] && [[ "$(priv_dato carpeta)" =~ ^[A-Za-z0-9_-]+$ ]] \
    && [[ "$(priv_dato rama)" =~ ^[A-Za-z0-9._/-]+$ ]] && [[ "$(priv_dato commit)" =~ ^[0-9a-f]{40}$ ]]
}
priv_baja() {     # archivo de la página app-iphone del repositorio privado -> destino
  local r id; r="$(priv_repo)"; [ -n "$r" ] || return 1
  id="$(ghx api "repos/$r/releases/tags/app-iphone" --jq ".assets[] | select(.name == \"$1\") | .id" 2>/dev/null)"
  [[ "$id" =~ ^[0-9]+$ ]] && ghx api -H 'Accept: application/octet-stream' "repos/$r/releases/assets/$id" > "$2" 2>/dev/null && [ -s "$2" ]
}
priv_latest() {   # baja version.txt de la app privada
  priv_baja version.txt "$PRIV/version.nuevo" || return 1
  mv "$PRIV/version.nuevo" "$PRIV/version.txt" && priv_sano
}
priv_dir()  { echo "$HOME/.gymtrack-instalador/privada/codigo"; }
priv_get_repo() {
  local r d rama; r="$(priv_repo)"; d="$(priv_dir)"; rama="$(priv_dato rama)"
  [ -n "$r" ] && [ -n "$rama" ] || { say "Falta entrar a GitHub (botón Entrar a GitHub)."; return 1; }
  # La clave la da gh en el momento: no queda escrita en la carpeta del código.
  local cred="!'$(command -v "$GH_DIR/bin/gh" || command -v gh)' auth git-credential"
  if [ -d "$d/.git" ]; then
    say "Bajando lo último de $(priv_dato nombre)..."
    git -C "$d" -c credential.helper= -c credential.helper="$cred" fetch -q --depth 1 origin "$rama" && git -C "$d" reset -q --hard FETCH_HEAD
  else
    say "Bajando $(priv_dato nombre) de GitHub..."
    git -c credential.helper= -c credential.helper="$cred" clone -q --depth 1 -b "$rama" "https://github.com/$r" "$d"
  fi
}

do_pcheck() {
  if gh_ok; then say "CHECK|gh|ok|"; else say "CHECK|gh|falta|"; fi
  if [ -n "$(priv_repo)" ] && priv_sano; then say "CHECK|privada|ok|$(priv_dato nombre)"; else say "CHECK|privada|falta|"; fi
}
do_psetup() {
  if [ -x "$GH_DIR/bin/gh" ] || command -v gh >/dev/null 2>&1; then say "El programa de GitHub ya está."; return 0; fi
  local v arch d f
  case "$(uname -m)" in aarch64) arch=arm64 ;; *) arch=amd64 ;; esac
  v="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/cli/cli/releases/latest | sed -n 's#.*/tag/v##p')"
  [[ "$v" =~ ^[0-9.]+$ ]] || fail "No pude ver la versión del programa de GitHub (¿hay internet?)."
  f="gh_${v}_linux_${arch}"; d="$(mktemp -d)"
  say "Bajando el programa oficial de GitHub ($v)..."
  curl -fsSL --retry 3 "https://github.com/cli/cli/releases/download/v$v/$f.tar.gz" -o "$d/$f.tar.gz" \
    && curl -fsSL --retry 3 "https://github.com/cli/cli/releases/download/v$v/gh_${v}_checksums.txt" -o "$d/sumas" || fail "No pude bajar el programa de GitHub."
  ( cd "$d" && grep " $f.tar.gz\$" sumas | sha256sum -c --quiet ) || fail "El programa de GitHub llegó incompleto. Probá otra vez."
  mkdir -p "$GH_DIR/bin" && tar -xzf "$d/$f.tar.gz" -C "$d" && mv "$d/$f/bin/gh" "$GH_DIR/bin/gh" || fail "No pude guardar el programa de GitHub."
  rm -rf "$d"; say "El programa de GitHub quedó listo."
}
do_plogin() {
  do_psetup
  if ! gh_ok; then
    say "Entrando a GitHub..."
    # gh muestra un código y la ventana abre github.com/login/device: ahí lo aprobás vos.
    ghx auth login --hostname github.com --git-protocol https --web --skip-ssh-key 2>&1 || fail "No se entró a GitHub."
    gh_ok || fail "No se entró a GitHub."
  fi
  do_pfind
}
do_pfind() {
  local r found=""
  gh_ok || fail "Falta entrar a GitHub."
  mkdir -p "$PRIV" && chmod 700 "$PRIV"
  say "Buscando tu app privada..."
  for r in $(ghx api 'user/repos?affiliation=owner&visibility=private&sort=pushed&per_page=100' --jq '.[].full_name' 2>/dev/null); do
    [[ "$r" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || continue
    ghx api "repos/$r/releases/tags/app-iphone" --jq .id >/dev/null 2>&1 || continue
    printf '%s\n' "$r" > "$PRIV/repo"
    if priv_latest; then found=1; break; fi
  done
  [ -n "$found" ] || { rm -f "$PRIV/repo"; fail "No encontré ninguna app privada con la página app-iphone en tus repositorios."; }
  say "PRIVADA|$(priv_dato nombre)"
  say "LISTO: encontré $(priv_dato nombre)."
}
do_plogout() { ghx auth logout --hostname github.com >/dev/null 2>&1; rm -f "$PRIV/repo" "$PRIV/version.txt"; say "LISTO: cerré la sesión de GitHub en esta PC."; }

get_repo() {
  if [ "${1:-}" = "privada" ]; then priv_get_repo; return; fi
  cd "$HOME" || return 1
  if [ -d "$REPO_DIR/.git" ]; then
    say "Bajando lo último de GitHub en $REPO_DIR ..."
    if ! git -C "$REPO_DIR" pull --ff-only; then
      say "No pude actualizar $REPO_DIR (¿cambios hechos a mano ahí?)."
      say "Revisalo con: cd $REPO_DIR && git status"
      return 1
    fi
  else
    say "Bajando GymTrack de GitHub a $REPO_DIR ..."
    git clone "$REPO_URL" "$REPO_DIR" || return 1
  fi
}

apt_one() {   # instala el primero de la lista que exista en este Ubuntu
  local p
  for p in "$@"; do
    if apt-cache show "$p" >/dev/null 2>&1; then
      sudo apt-get install -y "$p" && return 0
    fi
  done
  say "Aviso: no encontré ninguno de estos paquetes: $*"
  return 0
}

do_check() {
  load_swift
  if swift_ok; then say "CHECK|swift|ok|$(swift_ver)"; else say "CHECK|swift|falta|$(swift_ver)"; fi
  if command -v xtool >/dev/null 2>&1; then say "CHECK|xtool|ok|"; else say "CHECK|xtool|falta|"; fi
  if command -v swift >/dev/null 2>&1 && sdk_ok; then say "CHECK|sdk|ok|"; else say "CHECK|sdk|falta|"; fi
  if command -v idevice_id >/dev/null 2>&1; then say "CHECK|usb|ok|"; else say "CHECK|usb|falta|"; fi
  if [ -d "$REPO_DIR/.git" ]; then say "CHECK|repo|ok|$REPO_DIR"; else say "CHECK|repo|falta|"; fi
  if usbmux_env; then say "CHECK|relay|ok|$USBMUXD_SOCKET_ADDRESS"; else say "CHECK|relay|falta|$(win_host)"; fi
  say "CHECK|user|ok|$(whoami)"
}

do_setup() {
  local xip_win="${1:-}"
  cd "$HOME" || fail "no puedo entrar a $HOME"

  say ""
  say "== 1/5 Paquetes de Ubuntu =="
  say "Si te pide contraseña, es la de TU usuario de Ubuntu. Se escribe acá y no se guarda."
  sudo -v || fail "Sin sudo no puedo instalar los paquetes."
  sudo apt-get update || fail "apt-get update falló. ¿Hay internet?"
  sudo apt-get install -y curl git ca-certificates unzip binutils gnupg2 libc6-dev \
    libcurl4-openssl-dev libedit2 libpython3-dev libsqlite3-0 libxml2-dev libz3-dev \
    pkg-config tzdata zlib1g-dev coreutils usbmuxd libimobiledevice-utils \
    || fail "No se pudieron instalar los paquetes de Ubuntu."
  apt_one libfuse2t64 libfuse2
  apt_one libncurses-dev libncurses6
  apt_one libgcc-13-dev libgcc-12-dev libgcc-11-dev
  apt_one libstdc++-13-dev libstdc++-12-dev libstdc++-11-dev

  say ""
  say "== 2/5 Swift ($MIN_SWIFT o más) =="
  load_swift
  if swift_ok; then
    say "Swift ya está: $(swift_ver)"
  else
    if ! command -v swiftly >/dev/null 2>&1; then
      local tmp; tmp="$(mktemp -d)"
      ( cd "$tmp" \
        && curl -fsSLO "https://download.swift.org/swiftly/linux/swiftly-$(uname -m).tar.gz" \
        && tar zxf "swiftly-$(uname -m).tar.gz" \
        && ./swiftly init --quiet-shell-followup ) || fail "No se pudo instalar swiftly."
      load_swift
    fi
    swift_ok || swiftly install latest --use || fail "swiftly no pudo instalar Swift."
    load_swift
    swift_ok || fail "Swift quedó en '$(swift_ver)'. Se necesita $MIN_SWIFT o más."
    say "Swift listo: $(swift_ver)"
  fi

  say ""
  say "== 3/5 xtool =="
  if command -v xtool >/dev/null 2>&1; then
    say "xtool ya está."
  else
    curl -fL "https://github.com/xtool-org/xtool/releases/latest/download/xtool-$(uname -m).AppImage" -o /tmp/xtool \
      && chmod +x /tmp/xtool && sudo mv /tmp/xtool /usr/local/bin/xtool \
      || fail "No se pudo bajar xtool."
  fi
  xtool --help >/dev/null 2>&1 || fail "xtool no arranca (¿falta libfuse2?)."

  say ""
  say "== 4/5 Código de GymTrack =="
  get_repo || fail "No pude bajar el código."
  if ! grep -q '>>> gymtrack usbmux >>>' "$HOME/.bashrc" 2>/dev/null; then
    cat >> "$HOME/.bashrc" <<'RC'
# >>> gymtrack usbmux >>>
# Usa el servicio de Apple de Windows (Apple Devices/iTunes) para ver el iPhone.
if timeout 1 bash -c 'exec 3<>/dev/tcp/127.0.0.1/27015' 2>/dev/null; then
  export USBMUXD_SOCKET_ADDRESS=127.0.0.1:27015
else
  export USBMUXD_SOCKET_ADDRESS="$(ip route show default 2>/dev/null | awk '{print $3; exit}'):27015"
fi
# <<< gymtrack usbmux <<<
RC
    say "Agregué USBMUXD_SOCKET_ADDRESS a ~/.bashrc (para correr ./run.sh a mano)."
  fi

  say ""
  say "== 5/5 Apple ID y archivos de iOS (Xcode) =="
  if sdk_ok; then
    say "Los archivos de iOS ya están (swift sdk: darwin)."
  else
    [ -n "$xip_win" ] || fail "Falta el archivo Xcode .xip. Elegilo en la ventana y tocá Preparar otra vez."
    local xip dest
    xip="$(wslpath -u "$xip_win" 2>/dev/null || printf '%s' "$xip_win")"
    [ -f "$xip" ] || fail "No encuentro el .xip en: $xip_win"
    dest="$HOME/$(basename "$xip")"
    if [ ! -f "$dest" ] || [ "$(stat -c %s "$dest")" != "$(stat -c %s "$xip")" ]; then
      say "Copiando $(basename "$xip") a Ubuntu (son varios GB, tarda unos minutos)..."
      cp "$xip" "$dest" || fail "No se pudo copiar el .xip (¿hay espacio?)."
    fi
    say ""
    say "Ahora xtool te va a preguntar cosas. Respondé así:"
    say "  - Login mode: 1 (Password)"
    say "  - Email y contraseña de tu SEGUNDO Apple ID, y el código de 2 pasos."
    say "    Los escribís vos acá; este instalador no los ve ni los guarda."
    say "  - Path to Xcode.xip: $dest"
    say ""
    xtool setup || fail "xtool setup no terminó."
    load_swift
    sdk_ok || fail "xtool setup terminó, pero no veo el SDK darwin (swift sdk list)."
  fi

  say ""
  say "LISTO. Ya podés cerrar esta ventana y tocar Instalar."
}

# Carpeta, nombre y .ipa de cada app.
app_dir()  { case "${1:-web}" in nativo) echo "$REPO_DIR/ios-native" ;; privada) echo "$(priv_dir)/$(priv_dato carpeta)" ;; *) echo "$REPO_DIR/ios" ;; esac; }
app_name() { case "${1:-web}" in nativo) echo "GymTrack nativa" ;; privada) priv_dato nombre ;; *) echo "GymTrack" ;; esac; }
app_ipa()  { case "${1:-web}" in nativo) echo "GymTrackNative.ipa" ;; privada) priv_dato ipa ;; *) echo "GymTrack.ipa" ;; esac; }
app_repo() { [ "${1:-web}" = "privada" ] && priv_dir || echo "$REPO_DIR"; }

prep_build() {
  load_swift
  swift_ok || fail "Falta Swift. Tocá Preparar."
  command -v xtool >/dev/null 2>&1 || fail "Falta xtool. Tocá Preparar."
  sdk_ok || fail "Faltan los archivos de iOS (xtool setup). Tocá Preparar."
  get_repo "${1:-}" || fail "No pude actualizar el código."
}

dev_line() {   # udid, conexión (USB|WiFi), opción de ideviceinfo ("" o -n)
  local u="$1" c="$2" n="$3" name type ver
  name="$(ideviceinfo $n -u "$u" -k DeviceName 2>/dev/null)"
  type="$(ideviceinfo $n -u "$u" -k ProductType 2>/dev/null)"
  ver="$(ideviceinfo $n -u "$u" -k ProductVersion 2>/dev/null)"
  [ -n "$name" ] || name="(desbloqueá el iPhone y tocá Confiar)"
  say "DEVICE|$u|$name|$type|$ver|$c"
}

do_devices() {
  usbmux_env || fail "No llego al servicio de Apple de Windows (puerto 27015). Abrí Apple Devices o iTunes y conectá el iPhone."
  local usb net u found=0
  usb="$(idevice_id -l 2>/dev/null | sort -u)"
  net="$(idevice_id -n 2>/dev/null | sort -u)"
  for u in $usb; do dev_line "$u" USB ""; found=1; done
  # Por Wi-Fi solo aparecen si en Apple Devices/iTunes está activado
  # "Mostrar este iPhone cuando esté en Wi-Fi" y están en la misma red.
  for u in $net; do
    case " $(echo $usb) " in *" $u "*) continue ;; esac
    dev_line "$u" WiFi "-n"; found=1
  done
  [ "$found" = 1 ] || say "NINGUNO"
}

do_install() {
  export GYMTRACK_UDID="${1:-}"
  export GYMTRACK_CONN="${3:-}"   # usb | network | vacío (xtool elige)
  local app="${2:-web}" dir name
  export APP_UDID="$GYMTRACK_UDID" APP_CONN="$GYMTRACK_CONN"   # los mismos datos para la app privada
  [ "$app" != "privada" ] || priv_latest || fail "No pude ver tu app privada. Tocá Entrar a GitHub."
  dir="$(app_dir "$app")"; name="$(app_name "$app")"
  usbmux_env || fail "No llego al servicio de Apple de Windows (puerto 27015). Abrí Apple Devices o iTunes, conectá el iPhone y tocá Preparar."
  say "Servicio de Apple: $USBMUXD_SOCKET_ADDRESS"
  prep_build "$app"
  cd "$dir" || fail "No encuentro $dir (¿ya está en GitHub esa app?)"
  say "Compilando e instalando $name (la primera vez tarda varios minutos)..."
  if [ "$GYMTRACK_CONN" = "network" ]; then
    say "Instalando por Wi-Fi (el iPhone en la misma red, con iTunes o Apple Devices abierto en Windows)."
  fi
  local logf="$HOME/.gymtrack-instalador/ultima-instalacion.log" st errline
  mkdir -p "$HOME/.gymtrack-instalador"
  stdbuf -oL -eL ./run.sh 2>&1 | tee "$logf"
  st="${PIPESTATUS[0]}"
  if [ "$st" != 0 ]; then
    say ""
    # xtool no abre la app después de instalar, así que si llegó a "Verifying 100%"
    # la app quedó instalada aunque después haya salido un error.
    if tr '\r' '\n' < "$logf" | grep -qE '^\[Verifying\] *100%'; then
      say "INSTALADO_CON_AVISO"
      say "La app quedó instalada, pero xtool terminó con un error al final."
    else
      # ¿Falló al compilar (antes de tocar el iPhone) o al instalar?
      # compilar = no compiló; enviar = compiló pero no llegó al iPhone; instalar = falló en el iPhone.
      if tr '\r' '\n' < "$logf" | grep -q 'Installing to device'; then say "STAGE|instalar"
      elif tr '\r' '\n' < "$logf" | grep -q 'Build complete'; then say "STAGE|enviar"
      else say "STAGE|compilar"; fi
      tr '\r' '\n' < "$logf" | grep -E ': error: |^error: ' | head -5 | sed 's/^/BUILDERR|/'
      errline="$(tr '\r' '\n' < "$logf" | grep -E '^(Error|error|fatal)[: ]|: error: ' | tail -1)"
      [ -n "$errline" ] || errline="$(tr '\r' '\n' < "$logf" | grep -v '^[[:space:]]*$' | tail -1)"
      say "ERRORLINE|$errline"
      auth_line
      fail "La instalación falló (mirá el detalle arriba). La app que ya estaba en el iPhone no se tocó."
    fi
  fi
  say "APP|$app"
  say "COMMIT|$(git -C "$(app_repo "$app")" rev-parse HEAD)"
  say "LISTO: $name quedó instalado. Dura 7 días; para renovar, volvé a tocar Instalar."
}

do_ipa() {
  local win_dir="${1:-}" app="${2:-web}" dir ipa
  [ "$app" != "privada" ] || priv_latest || fail "No pude ver tu app privada. Tocá Entrar a GitHub."
  dir="$(app_dir "$app")"; ipa="$(app_ipa "$app")"
  prep_build "$app"
  cd "$dir" || fail "No encuentro $dir (¿ya está en GitHub esa app?)"
  stdbuf -oL -eL ./run.sh ipa || fail "No se pudo crear el .ipa."
  if [ -n "$win_dir" ]; then
    local d; d="$(wslpath -u "$win_dir" 2>/dev/null)"
    if [ -n "$d" ] && cp "xtool/$ipa" "$d/$ipa"; then
      say "LISTO: copié $ipa a $win_dir"
    fi
  fi
}

# Archivos que van adentro de cada app (para saber si hay versión nueva).
app_paths() {
  if [ "${1:-web}" = "nativo" ]; then
    printf '%s\n' ios-native assets/ejercicios ':(exclude)ios-native/README.md'
  else
    printf '%s\n' index.html reset-password.html style.css app.js config.js supabase-client.js \
      manifest.webmanifest sw.js js assets ios ':(exclude)ios/windows' ':(exclude)ios/README.md'
  fi
}

do_changed() {
  local app="${1:-web}" since="${2:-}" remote
  if [ "$app" = "privada" ]; then   # el commit de la versión lista: cambia solo cuando cambió la app
    priv_latest || fail "No pude revisar GitHub (¿hay internet? ¿venció la sesión de GitHub?)."
    remote="$(priv_dato commit)"; say "REMOTE|$remote"
    if [ "$remote" = "$since" ]; then say "CHANGED|no"; else say "CHANGED|si"; fi; return 0
  fi
  [ -d "$REPO_DIR/.git" ] || { say "CHANGED|si"; return 0; }
  git -C "$REPO_DIR" fetch -q origin main || fail "No pude revisar GitHub (¿hay internet?)."
  remote="$(git -C "$REPO_DIR" rev-parse FETCH_HEAD)"
  say "REMOTE|$remote"
  if [ -z "$since" ] || ! git -C "$REPO_DIR" cat-file -e "$since^{commit}" 2>/dev/null; then
    say "CHANGED|si"; return 0
  fi
  local paths=(); mapfile -t paths < <(app_paths "$app")
  if git -C "$REPO_DIR" diff --quiet "$since" "$remote" -- "${paths[@]}"; then say "CHANGED|no"; else say "CHANGED|si"; fi
}

do_authstatus() {
  load_swift
  auth_line
}

do_relogin() {
  local email="${1:-}" pw="" st
  [ -n "$email" ] || fail "Falta el correo del Apple ID."
  IFS= read -r pw || true
  pw="${pw#$'\xEF\xBB\xBF'}"   # por si Windows mandó un BOM antes
  [ -n "$pw" ] || fail "No llegó la contraseña."
  load_swift
  say "Iniciando sesión de nuevo con $email (un solo intento)..."
  # La contraseña va por la entrada estándar de xtool, no como argumento.
  # Si Apple pide el código de 2 pasos, xtool no recibe nada más y se detiene.
  printf '%s\n' "$pw" | xt auth login --username "$email" --mode password 2>&1 | grep -v -i '^password'
  st="${PIPESTATUS[1]}"
  pw=""
  [ "$st" = 0 ] || fail "No se pudo iniciar sesión (¿Apple pidió el código de 2 pasos?)."
  say "RELOGIN|ok"
}


# ---------- Modo "app lista" ------------------------------------------------------
do_lcheck() {
  if xt_ok; then say "CHECK|xtool|ok|"; else say "CHECK|xtool|falta|"; fi
  if xt_ok && xt auth status 2>/dev/null | grep -q '^Logged in'; then say "CHECK|auth|ok|"; else say "CHECK|auth|falta|"; fi
  if port_open 127.0.0.1; then say "CHECK|relay|ok|127.0.0.1 (mirrored)"
  else
    local h; h="$(win_host)"
    if [ -n "$h" ] && port_open "$h"; then say "CHECK|relay|ok|$h"; else say "CHECK|relay|falta|$h"; fi
  fi
  say "CHECK|user|ok|$(id -un)"
}

do_lsetup() {
  say "== Bajando xtool (firma e instala la app; no hace falta Xcode) =="
  if ! command -v curl >/dev/null 2>&1; then
    if [ "$(id -u)" = 0 ]; then apt-get update -qq && apt-get install -y -qq curl ca-certificates || fail "No pude instalar curl."
    else fail "Falta curl en Ubuntu."; fi
  fi
  mkdir -p "$XT_DIR" || fail "No pude crear $XT_DIR"
  local arch; arch="$(uname -m)"
  if [ ! -x "$XT_DIR/squashfs-root/AppRun" ] || [ "${1:-}" = "nuevo" ]; then
    curl -fL --retry 3 --progress-bar "https://github.com/xtool-org/xtool/releases/latest/download/xtool-$arch.AppImage" \
      -o "$XT_DIR/xtool.AppImage.part" || fail "No pude bajar xtool (¿hay internet?)."
    mv "$XT_DIR/xtool.AppImage.part" "$XT_DIR/xtool.AppImage" && chmod +x "$XT_DIR/xtool.AppImage"
    rm -rf "$XT_DIR/squashfs-root"
    ( cd "$XT_DIR" && ./xtool.AppImage --appimage-extract >/dev/null ) || fail "No pude desarmar xtool."
    rm -f "$XT_DIR/xtool.AppImage"
  fi
  xt --help >/dev/null 2>&1 || fail "xtool no arranca."
  say "xtool listo."
  say "LISTO"
}

do_login() {
  local email="${1:-}"
  [ -n "$email" ] || fail "Falta el correo del Apple ID."
  xt_ok || fail "Falta xtool. Tocá Preparar todo."
  say "Iniciando sesión en Apple con $email..."
  # xtool lee de la entrada estándar: primero la contraseña y, si Apple la pide,
  # después el código de 2 pasos (lo escribe la ventana). Nada de esto se guarda acá.
  # Sin filtros en el medio: el aviso "Code: " no termina en salto de línea y un
  # filtro lo retendría, y la ventana no sabría que tiene que preguntar el código.
  xt auth login --username "$email" --mode password 2>&1
  auth_line
  xt auth status 2>/dev/null | grep -q '^Logged in' || fail "No se pudo iniciar sesión."
  say "LOGIN|ok"
}

# DEVICE|udid|nombre|||USB o WiFi, con xtool (no necesita libimobiledevice).
do_ldevices() {
  usbmux_env || fail "No llego al servicio de Apple de Windows (puerto 27015). Abrí iTunes o Apple Devices y conectá el iPhone."
  xt_ok || fail "Falta xtool. Tocá Preparar todo."
  local out found=0 line name conn udid
  out="$(timeout 10 "$(xt_bin)" devices 2>/dev/null | tr '\r' '\n')"
  while IFS= read -r line; do
    case "$line" in *" ["*"]: "*) ;; *) continue ;; esac
    name="${line%% \[*}"; udid="${line##*]: }"; conn="${line#* \[}"; conn="${conn%%]*}"
    case "$conn" in *etwork*|*ifi*) conn=WiFi ;; *) conn=USB ;; esac
    say "DEVICE|$udid|$name|||$conn"; found=1
  done <<< "$out"
  [ "$found" = 1 ] || say "NINGUNO"
}

latest_info() {   # baja version.txt de GitHub a $1
  curl -fsSL --retry 2 --connect-timeout 20 --max-time 90 "$LISTO_URL/version.txt" -o "$1.part" 2>/dev/null \
    && grep -qE '^commit=[0-9a-f]{40}' "$1.part" && mv "$1.part" "$1"
}

do_llatest() {
  if [ "${1:-}" = "privada" ]; then
    priv_latest || fail "No pude ver tu app privada en GitHub (¿hay internet? ¿venció la sesión de GitHub?)."
    say "LATEST|$(priv_dato commit)|$(priv_dato fecha)"; return 0
  fi
  local d="$HOME/.gymtrack-instalador/listo"; mkdir -p "$d"
  latest_info "$d/version-github.txt" || fail "No pude ver la versión lista en GitHub (¿hay internet?)."
  say "LATEST|$(sed -n 's/^commit=//p' "$d/version-github.txt")|$(sed -n 's/^fecha=//p' "$d/version-github.txt")"
}

# GymTrack: deja en la carpeta $1 la última versión de $2 y sus datos en version-$2.txt.
# Si GitHub no contesta (o justo está publicando), sirve la última que quedó bajada: lo
# que importa al renovar es la firma nueva, no la versión.
suma_de() { sed -n "s/^sha256_$2=//p" "$1" 2>/dev/null | tr -d '\r'; }
ipa_ok()  { [ -s "$2" ] && [ -n "$1" ] && [ "$(sha256sum "$2" | cut -d' ' -f1)" = "$1" ]; }
baja_lista() {
  local d="$1" ipa="$2" name="$3" mine="$1/version-$2.txt" new="$1/version-nueva.txt" sum
  rm -f "$new"
  if latest_info "$new"; then
    sum="$(suma_de "$new" "$ipa")"
    if ipa_ok "$sum" "$d/$ipa"; then mv "$new" "$mine"; say "$name ya estaba bajada."; return 0; fi
    say "Bajando $name ya armada..."
    if [ -n "$sum" ] && curl -fL --retry 3 --connect-timeout 20 --progress-bar "$LISTO_URL/$ipa" -o "$d/$ipa.part" && ipa_ok "$sum" "$d/$ipa.part"; then
      mv "$d/$ipa.part" "$d/$ipa" && mv "$new" "$mine"; return 0
    fi
    rm -f "$d/$ipa.part"
  fi
  if ipa_ok "$(suma_de "$mine" "$ipa")" "$d/$ipa"; then
    say "Aviso: no pude bajar la última versión de GitHub; uso la que ya estaba bajada."; return 0
  fi
  fail "No pude bajar $name de GitHub (¿hay internet?). Probá otra vez en unos minutos."
}

do_linstall() {
  local udid="${1:-}" app="${2:-nativo}" conn="${3:-}" name ipa d commit sum vt
  d="$HOME/.gymtrack-instalador/listo"
  if [ "$app" = "privada" ]; then
    d="$PRIV"
    # Sin internet de GitHub igual se puede renovar con la última que quedó bajada.
    priv_latest || { priv_sano && [ -s "$d/$(app_ipa privada)" ] && say "Aviso: no pude revisar GitHub; uso la versión que ya estaba bajada."; } \
      || fail "No pude ver tu app privada en GitHub. Tocá Entrar a GitHub."
  fi
  name="$(app_name "$app")"; ipa="$(app_ipa "$app")"; mkdir -p "$d"
  usbmux_env || fail "No llego al servicio de Apple de Windows (puerto 27015). Abrí iTunes o Apple Devices, conectá el iPhone y tocá Preparar todo."
  say "Servicio de Apple: $USBMUXD_SOCKET_ADDRESS"
  xt_ok || fail "Falta xtool. Tocá Preparar todo."
  vt="$d/version.txt"
  if [ "$app" = "privada" ]; then
    sum="$(suma_de "$vt" "$ipa")"
    [ -n "$sum" ] || fail "La versión lista de GitHub viene incompleta."
    if ! ipa_ok "$sum" "$d/$ipa"; then
      say "Bajando $name ya armada..."
      priv_baja "$ipa" "$d/$ipa.part" || fail "No pude bajar $name de GitHub."
      ipa_ok "$sum" "$d/$ipa.part" || { rm -f "$d/$ipa.part"; fail "El archivo bajado no coincide con el de GitHub (se cortó la descarga). Probá otra vez."; }
      mv "$d/$ipa.part" "$d/$ipa"
    else say "$name ya estaba bajada."; fi
  else
    baja_lista "$d" "$ipa" "$name"; vt="$d/version-$ipa.txt"
  fi
  commit="$(sed -n 's/^commit=//p' "$vt" | tr -d '\r')"
  [ -n "$commit" ] || fail "La versión lista de GitHub viene incompleta."
  say "Versión ${commit:0:7}."
  local args=()
  [ -n "$udid" ] && args+=(-u "$udid")
  case "$conn" in usb) args+=(--usb) ;; network) args+=(--network) ;; esac
  [ "$conn" = "network" ] && say "Instalando por Wi-Fi (el iPhone en la misma red, con iTunes o Apple Devices abierto en Windows)."
  say "Firmando con tu Apple ID e instalando $name..."
  local logf="$HOME/.gymtrack-instalador/ultima-instalacion.log" st errline
  # La entrada estándar sigue abierta: si Apple pide cambiar el certificado de otra
  # PC, xtool pregunta "Continue? (yes/no)" y la ventana te lo pregunta a vos.
  # Con tope de 15 minutos: si el iPhone no aparece, xtool esperaría para siempre.
  timeout --foreground 900 stdbuf -oL -eL "$(xt_bin)" install "${args[@]}" "$d/$ipa" 2>&1 | tee "$logf"
  st="${PIPESTATUS[0]}"
  if [ "$st" != 0 ] && ! tr '\r' '\n' < "$logf" | grep -q 'Successfully installed'; then
    say ""
    if tr '\r' '\n' < "$logf" | grep -qE '^\[Verifying\] *100%'; then
      say "INSTALADO_CON_AVISO"
      say "La app quedó instalada, pero xtool terminó con un error al final."
    else
      if tr '\r' '\n' < "$logf" | grep -q 'Installing to device'; then say "STAGE|instalar"; else say "STAGE|enviar"; fi
      errline="$(tr '\r' '\n' < "$logf" | grep -E '^(Error|error|fatal)[: ]' | tail -1)"
      [ "$st" != 124 ] || errline="Error: pasaron 15 minutos y el iPhone no contestó. Desbloquealo y probá otra vez."
      [ -n "$errline" ] || errline="$(tr '\r' '\n' < "$logf" | grep -v '^[[:space:]]*$' | tail -1)"
      say "ERRORLINE|$errline"
      auth_line
      fail "La instalación falló (mirá el detalle arriba). La app que ya estaba en el iPhone no se tocó."
    fi
  fi
  say "APP|$app"
  say "COMMIT|$commit"
  say "LISTO: $name quedó instalado. Dura 7 días; para renovar, volvé a tocar Instalar."
}

# Cancelar desde la ventana: cerrar wsl.exe no corta lo que ya corre acá. Cada tarea lleva su
# marca en el entorno (la heredan todos sus programas), así que se corta esa y ninguna otra.
do_cancelar() {
  local tag="${1:-}" s p pids
  [[ "$tag" =~ ^[0-9a-f]{32}$ ]] || fail "Falta qué cancelar."
  for s in TERM KILL; do
    pids=()
    for p in /proc/[0-9]*/environ; do
      tr '\0' '\n' < "$p" 2>/dev/null | grep -qxF "GYMTRACK_TAREA=$tag" && { p="${p#/proc/}"; pids+=("${p%/environ}"); }
    done 2>/dev/null
    [ "${#pids[@]}" -gt 0 ] || break
    kill "-$s" "${pids[@]}" 2>/dev/null; sleep 1
  done
  say "CANCELADO"
}

export NO_COLOR=1
action="${1:-check}"; shift || true
case "$action" in
  check)   do_check ;;
  setup)   ( do_setup "$@" ); status=$?; say ""; read -r -p "Presioná Enter para cerrar esta ventana." _ || true; exit $status ;;
  appleid) load_swift; xtool setup; status=$?; read -r -p "Presioná Enter para cerrar esta ventana." _ || true; exit $status ;;
  devices) sleep "${1:-0}"; do_devices ;;
  install) do_install "$@" ;;
  ipa)     do_ipa "$@" ;;
  changed) do_changed "$@" ;;
  authstatus) do_authstatus ;;
  relogin) do_relogin "$@" ;;
  lcheck)  do_lcheck ;;
  lsetup)  do_lsetup "$@" ;;
  login)   do_login "$@" ;;
  ldevices) sleep "${1:-0}"; do_ldevices ;;
  llatest) do_llatest "$@" ;;
  pcheck)  do_pcheck ;;
  psetup)  do_psetup ;;
  plogin)  do_plogin ;;
  pfind)   do_pfind ;;
  plogout) do_plogout ;;
  linstall) do_linstall "$@" ;;
  cancelar) do_cancelar "$@" ;;
  *)       fail "Acción desconocida: $action" ;;
esac
# Salir acá mismo: si al copiar se colara algo después (un \r de Windows), no se ejecuta.
exit $?
