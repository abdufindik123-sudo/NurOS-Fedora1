#!/bin/sh
# NurOS (FreeBSD tabanlı) kurulum betiği.
# Kurulum sırasında (chroot içinde) ya da kurulu bir FreeBSD'de root olarak çalışır.
export ASSUME_ALWAYS_YES=yes
KAYNAK="${NUR_KAYNAK:-https://raw.githubusercontent.com/abdufindik123-sudo/NurOS/main/nuros-fedora.sh}"
WORK=/tmp/nuros-kur
mkdir -p "$WORK" /usr/local/bin /usr/share/nuros /usr/local/share/applications \
  /usr/local/etc/xdg/autostart /usr/local/etc/X11/xorg.conf.d

soyle() { echo; echo ">>> $*"; }
pk() { for p in "$@"; do pkg install -y "$p" || echo "UYARI: kurulamadı: $p"; done; }
pk_ara() {
  pkg install -y "$1" >/dev/null 2>&1 && return 0
  alt=$(pkg search -q "$2" 2>/dev/null | head -1)
  if [ -n "$alt" ]; then pkg install -y "$alt" || echo "UYARI: $alt kurulamadı"; else echo "UYARI: $1 bulunamadı"; fi
}

ana() {
soyle "Ağ ve sertifikalar hazırlanıyor"
certctl rehash >/dev/null 2>&1
[ -s /etc/resolv.conf ] || printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/resolv.conf
i=0
while ! fetch -qo /dev/null https://pkg.freebsd.org/ 2>/dev/null; do
  i=$((i + 1)); [ "$i" -ge 30 ] && break; sleep 2
done

soyle "Paket listesi güncelleniyor"
pkg update -f

soyle "Masaüstü (KDE Plasma) kuruluyor — bu uzun sürer, sabırlı ol"
pkg install -y xorg plasma6-plasma sddm dbus || echo "UYARI: ana masaüstü paketleri kurulamadı"
pk konsole dolphin ark spectacle kdialog falkon sudo dejavu noto-basic pulseaudio python3

soyle "Python kitaplıkları (Dinamik Ada ve tarayıcı için)"
PY=$(python3 -c 'import sys; print("py%d%d" % sys.version_info[:2])' 2>/dev/null || echo py311)
pk_ara "${PY}-pillow" "pillow"
pk_ara "${PY}-qt6-pyqt" "qt6-pyqt"
pk_ara "${PY}-qt6-webengine" "qt6-webengine"

soyle "Ekran kartı sürücüleri"
PCI=$(pciconf -lv 2>/dev/null)
if echo "$PCI" | grep -qi vmware; then
  pk xf86-video-vmware open-vm-tools; sysrc vmware_guestd_enable=YES
elif echo "$PCI" | grep -qiE 'virtualbox|innotek'; then
  pk virtualbox-ose-additions; sysrc vboxguest_enable=YES vboxservice_enable=YES
else
  pk drm-kmod
  VEN=$(echo "$PCI" | grep -B3 -E 'class *= display' | grep -i vendor)
  if echo "$VEN" | grep -qi intel; then sysrc kld_list+="i915kms"
  elif echo "$VEN" | grep -qiE 'amd|ati|advanced micro'; then sysrc kld_list+="amdgpu"; fi
fi

soyle "Sistem ayarları"
sysrc dbus_enable=YES sddm_enable=YES sddm_lang="tr_TR" hostname="nuros" keymap="tr.kbd" ifconfig_DEFAULT=DHCP
grep -q recvspace /etc/sysctl.conf 2>/dev/null || printf 'net.local.stream.recvspace=65536\nnet.local.stream.sendspace=65536\n' >> /etc/sysctl.conf
cp /usr/share/zoneinfo/Europe/Istanbul /etc/localtime 2>/dev/null
grep -q loader_menu_title /boot/loader.conf 2>/dev/null || cat >> /boot/loader.conf <<'E'
loader_menu_title="NurOS"
loader_brand="none"
loader_logo="none"
autoboot_delay="3"
snd_hda_load="YES"
E
cat > /usr/local/etc/X11/xorg.conf.d/10-keyboard.conf <<'E'
Section "InputClass"
    Identifier "NurOS klavye"
    MatchIsKeyboard "on"
    Option "XkbLayout" "tr"
EndSection
E

soyle "Kullanıcı: nur   Şifre: nuros   (ilk girişten sonra 'passwd' ile değiştir!)"
pw groupshow video >/dev/null 2>&1 || pw groupadd video
id nur >/dev/null 2>&1 || pw useradd nur -m -G wheel,operator,video -s /bin/sh -c "NurOS"
echo nuros | pw usermod nur -h 0
echo nuros | pw usermod root -h 0
mkdir -p /usr/local/etc/sudoers.d
echo '%wheel ALL=(ALL:ALL) ALL' > /usr/local/etc/sudoers.d/wheel
cat > /home/nur/.login_conf <<'E'
me:\
	:charset=UTF-8:\
	:lang=tr_TR.UTF-8:
E
chown nur:nur /home/nur/.login_conf
SES=$(ls /usr/local/share/xsessions 2>/dev/null | grep -i plasma | head -1)
[ -n "$SES" ] || SES=plasmax11.desktop
cat > /usr/local/etc/sddm.conf <<E
[Autologin]
User=nur
Session=$SES
Relogin=false

[Theme]
Current=breeze
E

soyle "NurOS arayüzü (temalar, logolar, Dinamik Ada) hazırlanıyor"
fetch -qo "$WORK/kaynak.sh" "$KAYNAK" || SSL_NO_VERIFY_PEER=1 fetch -qo "$WORK/kaynak.sh" "$KAYNAK"
cek() {
  awk -v d="$1" '$0 ~ ("<<\047" d "\047$") {on=1; next} $0 == d {on=0} on' "$WORK/kaynak.sh" > "$2"
  [ -s "$2" ] || echo "UYARI: $1 parçası alınamadı"
}
cek NURDOSYA_gfx_py "$WORK/gfx.py"
cek NURDOSYA_nur_island /usr/local/bin/nur-island
cek NURDOSYA_nur_tema /usr/local/bin/nur-tema
cek NURDOSYA_nur_ui_kur /usr/local/bin/nur-ui-kur
cek NURDOSYA_nur_tarayici /usr/local/bin/nur-tarayici

python3 - <<'PY'
import re
def yama(yol, f):
    s = open(yol, encoding="utf-8").read()
    s = f(s)
    open(yol, "w", encoding="utf-8").write(s)

yama("/tmp/nuros-kur/gfx.py", lambda s: s.replace(
    '    for p in ("/usr/share/fonts/dejavu-sans-fonts/DejaVuSans-Bold.ttf",',
    '    for p in ("/usr/local/share/fonts/dejavu/DejaVuSans-Bold.ttf",\n              "/usr/share/fonts/dejavu-sans-fonts/DejaVuSans-Bold.ttf",'))

PIL = '''def pil():
    try:
        v = int(subprocess.run(["sysctl", "-n", "hw.acpi.battery.life"], capture_output=True, text=True, timeout=1).stdout.strip())
        return v if 0 <= v <= 100 else None
    except Exception:
        return None

def ses():
    try:
        import re
        o = subprocess.run(["mixer", "-s", "vol"], capture_output=True, text=True, timeout=1).stdout
        v = float(re.findall(r"[0-9.]+", o)[0])
        return int(v * 100) if v <= 1.0 else int(v)
    except Exception:
        return None

class Ada'''

def island(s):
    s = s.replace("#!/usr/bin/python3", "#!/usr/bin/env python3")
    s = re.sub(r"def pil\(\):.*?\nclass Ada", PIL, s, count=1, flags=re.S)
    s = s.replace('calistir("wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "5%+")',
                  'calistir("sh", "-c", "mixer vol=+5% 2>/dev/null || mixer vol +5")')
    s = s.replace('calistir("wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "5%-")',
                  'calistir("sh", "-c", "mixer vol=-5% 2>/dev/null || mixer vol -5")')
    s = s.replace('("Android", "waydroid show-full-ui")', '("Dosyalar", "dolphin")')
    return s
yama("/usr/local/bin/nur-island", island)
for d in ("/usr/local/bin/nur-tema", "/usr/local/bin/nur-tarayici"):
    yama(d, lambda s: s.replace("#!/usr/bin/python3", "#!/usr/bin/env python3"))
PY
chmod +x /usr/local/bin/nur-island /usr/local/bin/nur-tema /usr/local/bin/nur-ui-kur /usr/local/bin/nur-tarayici
python3 "$WORK/gfx.py" /usr/share/nuros || echo "UYARI: temalar üretilemedi (py-pillow eksik olabilir)"

cat > /usr/local/share/applications/nur-tarayici.desktop <<'E'
[Desktop Entry]
Type=Application
Name=Nur Tarayıcı
Exec=sh -c "nur-tarayici %u || falkon %u"
Icon=/usr/share/nuros/logo-okyanus.png
Categories=Network;WebBrowser;
MimeType=x-scheme-handler/http;x-scheme-handler/https;text/html;
E
cat > /usr/local/share/applications/nur-tema.desktop <<'E'
[Desktop Entry]
Type=Application
Name=NurOS Tema Değiştir
Exec=nur-tema sonraki
Icon=/usr/share/nuros/logo-gece.png
Categories=Settings;
E
cat > /usr/local/etc/xdg/autostart/nur-ui-kur.desktop <<'E'
[Desktop Entry]
Type=Application
Name=NurOS Arayüz
Exec=nur-ui-kur
OnlyShowIn=KDE;
E
cat > /usr/local/etc/xdg/baloofilerc <<'E'
[Basic Settings]
Indexing-Enabled=false
E
cat > /usr/local/etc/xdg/kxkbrc <<'E'
[Layout]
LayoutList=tr
Use=true
E
mkdir -p /usr/local/share/sddm/themes/breeze
cat > /usr/local/share/sddm/themes/breeze/theme.conf.user <<'E'
[General]
type=image
background=/usr/share/nuros/duvar-aurora.jpg
E

soyle "Kimlik (NurOS adı)"
cat > /etc/motd.template <<'E'

  NurOS

E
rm -f /etc/os-release
cat > /etc/os-release <<'E'
NAME="NurOS"
PRETTY_NAME="NurOS"
ID=nuros
ID_LIKE=freebsd
HOME_URL="https://github.com/abdufindik123-sudo/NurOS"
E

soyle "NurOS kurulumu bitti! Yeniden başlatınca masaüstü açılır. Kullanıcı: nur  Şifre: nuros"
}

ana 2>&1 | tee /var/log/nuros-kurulum.log
