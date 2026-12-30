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
# [app]: "web" (GymTrack con la web adentro, carpeta ios/, por defecto) o
#        "nativo" (GymTrack nativa, todo nativo, carpeta ios-native/).
set -uo pipefail

REPO_URL="https://github.com/rsantiago21/gymtracksantiago"
REPO_DIR="$HOME/gymtracksantiago"
MIN_SWIFT="6.4"
export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"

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

get_repo() {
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
app_dir()  { [ "${1:-web}" = "nativo" ] && echo "$REPO_DIR/ios-native" || echo "$REPO_DIR/ios"; }
app_name() { [ "${1:-web}" = "nativo" ] && echo "GymTrack nativa" || echo "GymTrack"; }
app_ipa()  { [ "${1:-web}" = "nativo" ] && echo "GymTrackNative.ipa" || echo "GymTrack.ipa"; }

prep_build() {
  load_swift
  swift_ok || fail "Falta Swift. Tocá Preparar."
  command -v xtool >/dev/null 2>&1 || fail "Falta xtool. Tocá Preparar."
  sdk_ok || fail "Faltan los archivos de iOS (xtool setup). Tocá Preparar."
  get_repo || fail "No pude actualizar el código."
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
  dir="$(app_dir "$app")"; name="$(app_name "$app")"
  usbmux_env || fail "No llego al servicio de Apple de Windows (puerto 27015). Abrí Apple Devices o iTunes, conectá el iPhone y tocá Preparar."
  say "Servicio de Apple: $USBMUXD_SOCKET_ADDRESS"
  prep_build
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
      if xtool auth status 2>/dev/null | grep -q '^Logged in'; then say "AUTH|si"; else say "AUTH|no"; fi
      fail "La instalación falló (mirá el detalle arriba). La app que ya estaba en el iPhone no se tocó."
    fi
  fi
  say "COMMIT|$(git -C "$REPO_DIR" rev-parse HEAD)"
  say "LISTO: $name quedó instalado. Dura 7 días; para renovar, volvé a tocar Instalar."
}

do_ipa() {
  local win_dir="${1:-}" app="${2:-web}" dir ipa
  dir="$(app_dir "$app")"; ipa="$(app_ipa "$app")"
  prep_build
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
  if xtool auth status 2>/dev/null | grep -q '^Logged in'; then say "AUTH|si"; else say "AUTH|no"; fi
}

do_relogin() {
  local email="${1:-}" pw="" st
  [ -n "$email" ] || fail "Falta el correo del Apple ID."
  IFS= read -r pw || true
  [ -n "$pw" ] || fail "No llegó la contraseña."
  load_swift
  say "Iniciando sesión de nuevo con $email (un solo intento)..."
  # La contraseña va por la entrada estándar de xtool, no como argumento.
  # Si Apple pide el código de 2 pasos, xtool no recibe nada más y se detiene.
  printf '%s\n' "$pw" | xtool auth login --username "$email" --mode password 2>&1 | grep -v -i '^password'
  st="${PIPESTATUS[1]}"
  pw=""
  [ "$st" = 0 ] || fail "No se pudo iniciar sesión (¿Apple pidió el código de 2 pasos?)."
  say "RELOGIN|ok"
}

export NO_COLOR=1
action="${1:-check}"; shift || true
case "$action" in
  check)   do_check ;;
  setup)   ( do_setup "$@" ); status=$?; say ""; read -r -p "Presioná Enter para cerrar esta ventana." _ || true; exit $status ;;
  appleid) load_swift; xtool setup; status=$?; read -r -p "Presioná Enter para cerrar esta ventana." _ || true; exit $status ;;
  devices) do_devices ;;
  install) do_install "$@" ;;
  ipa)     do_ipa "$@" ;;
  changed) do_changed "$@" ;;
  authstatus) do_authstatus ;;
  relogin) do_relogin "$@" ;;
  *)       fail "Acción desconocida: $action" ;;
esac
# Salir acá mismo: si al copiar se colara algo después (un \r de Windows), no se ejecuta.
exit $?
