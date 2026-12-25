#!/bin/bash
# NurOS (Arch tabanlı) ISO oluşturucu — Arch konteyneri içinde çalışır
set -e
cd "$(dirname "$0")"

pacman -Syu --noconfirm --needed archiso python-pillow ttf-dejavu git curl
rm -rf nuros-arch && mkdir -p nuros-arch && cd nuros-arch
W="$PWD"
cp -r /usr/share/archiso/configs/releng profile
P=profile
A=$P/airootfs
mkdir -p $A/usr/local/bin $A/usr/share/nuros $A/usr/share/applications $A/etc/xdg/autostart \
  $A/etc/sddm.conf.d $A/etc/systemd/system/multi-user.target.wants $A/etc/sudoers.d \
  $A/etc/skel/Desktop $A/usr/share/sddm/themes/breeze

# ---------- Betikler ----------
# Ortak parçalar (tema üretici, Dinamik Ada, tema değiştirici, tarayıcı) eski depodaki dosyadan alınır
KAYNAK="${NUR_KAYNAK:-https://raw.githubusercontent.com/abdufindik123-sudo/NurOS/main/nuros-fedora.sh}"
curl -fsSL "$KAYNAK" -o "$W/kaynak.sh" || { echo "HATA: ortak parçalar indirilemedi: $KAYNAK"; exit 1; }
cek() {
  awk -v d="$1" '$0 ~ ("<<\047" d "\047$") {on=1; next} $0 == d {on=0} on' "$W/kaynak.sh" > "$2"
  [ -s "$2" ] || { echo "HATA: $1 parçası bulunamadı"; exit 1; }
}

cek NURDOSYA_gfx_py $W/gfx.py

cek NURDOSYA_nur_island $A/usr/local/bin/nur-island

cek NURDOSYA_nur_tema $A/usr/local/bin/nur-tema

cek NURDOSYA_nur_ui_kur $A/usr/local/bin/nur-ui-kur

cek NURDOSYA_nur_tarayici $A/usr/local/bin/nur-tarayici

cat > $A/usr/local/bin/nur-kur <<'NURDOSYA_nur_kur'
#!/bin/bash
# NurOS kurulum sihirbazı (DENEYSEL): canlı sistemi diske kopyalar. Önce sanal makinede dene!
if [ "$1" != "--uygula" ]; then
  kdialog --title "NurOS Kur" --warningcontinuecancel "Seçeceğin diskteki HER ŞEY silinecek.\n\nBu sihirbaz deneyseldir; önce sanal makinede dene." || exit 0
  BOOTDEV=""
  SRC=$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null)
  [ -n "$SRC" ] && BOOTDEV=$(lsblk -no PKNAME "$SRC" 2>/dev/null | head -1)
  ARGS=()
  while read -r n s; do
    [ "$n" = "/dev/$BOOTDEV" ] && continue
    ARGS+=("$n" "$n  ($s)")
  done < <(lsblk -dpno NAME,SIZE -e 7,11)
  [ ${#ARGS[@]} -gt 0 ] || { kdialog --error "Kurulabilecek disk bulunamadı."; exit 1; }
  DISK=$(kdialog --title "NurOS Kur" --menu "Hangi diske kurulsun?" "${ARGS[@]}") || exit 0
  HOST=$(kdialog --title "NurOS Kur" --inputbox "Bilgisayar adı" nuros) || exit 0
  KULLANICI=$(kdialog --title "NurOS Kur" --inputbox "Kullanıcı adı (küçük harf)" nur) || exit 0
  S1=$(kdialog --title "NurOS Kur" --password "Şifre") || exit 0
  S2=$(kdialog --title "NurOS Kur" --password "Şifre (tekrar)") || exit 0
  [ "$S1" = "$S2" ] && [ -n "$S1" ] || { kdialog --error "Şifreler uyuşmuyor ya da boş."; exit 1; }
  kdialog --title "NurOS Kur" --yesno "$DISK diskindeki her şey silinecek. Emin misin?" || exit 0
  exec konsole -e sudo env NUR_SIFRE="$S1" "$0" --uygula "$DISK" "$HOST" "$KULLANICI"
fi

# ---- Yönetici kısmı ----
set -e
DISK="$2"; HOST="$3"; KUL="$4"; SIFRE="$NUR_SIFRE"
umount -R /mnt 2>/dev/null || true
echo ">> Disk bölümleniyor: $DISK"
wipefs -af "$DISK"; sgdisk -Z "$DISK"
if [ -d /sys/firmware/efi ]; then
  EFI=1; sgdisk -n1:0:+512M -t1:ef00 -n2:0:0 -t2:8300 "$DISK"
else
  EFI=0; sgdisk -n1:0:+2M -t1:ef02 -n2:0:0 -t2:8300 "$DISK"
fi
partprobe "$DISK"; sleep 2
case "$DISK" in *[0-9]) P="${DISK}p" ;; *) P="$DISK" ;; esac
mkfs.ext4 -F "${P}2"
mount "${P}2" /mnt
if [ "$EFI" = 1 ]; then mkfs.fat -F32 "${P}1"; mount --mkdir "${P}1" /mnt/boot/efi; fi

echo ">> Sistem kopyalanıyor (birkaç dakika sürer)..."
rsync -aAXH --info=progress2 \
  --exclude='/dev/*' --exclude='/proc/*' --exclude='/sys/*' --exclude='/tmp/*' --exclude='/run/*' \
  --exclude='/mnt/*' --exclude='/media/*' --exclude='/lost+found' --exclude='/home/nur' \
  --exclude='/etc/sddm.conf.d/autologin-live.conf' \
  --exclude='/etc/systemd/system/multi-user.target.wants/nur-live-user.service' \
  --exclude='/etc/mkinitcpio.conf.d/archiso.conf' --exclude='/etc/mkinitcpio.d/linux.preset' \
  --exclude='/etc/sudoers.d/g_wheel' --exclude='/etc/machine-id' --exclude='/etc/fstab' \
  / /mnt/
mkdir -p /mnt/{dev,proc,sys,tmp,run,mnt,media,home}
genfstab -U /mnt > /mnt/etc/fstab

echo ">> Ayarlar yapılıyor..."
echo "$HOST" > /mnt/etc/hostname
printf '%%wheel ALL=(ALL:ALL) ALL\n' > /mnt/etc/sudoers.d/g_wheel; chmod 440 /mnt/etc/sudoers.d/g_wheel
arch-chroot /mnt /usr/bin/env KUL="$KUL" SIFRE="$SIFRE" EFI="$EFI" DISK="$DISK" /bin/bash -e <<'CHROOT'
userdel nur 2>/dev/null || true
useradd -m -G wheel,audio,video,storage,network -s /bin/bash "$KUL"
printf "%s:%s\n" "$KUL" "$SIFRE" | chpasswd
passwd -l root
systemd-machine-id-setup
rm -rf /home/nur
pacman -Sy --noconfirm linux
systemctl enable NetworkManager
sed -i 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="NurOS"/' /etc/default/grub
if [ "$EFI" = 1 ]; then
  grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=NurOS --removable
else
  grub-install --target=i386-pc "$DISK"
fi
grub-mkconfig -o /boot/grub/grub.cfg
CHROOT
umount -R /mnt
echo
echo ">> Kurulum bitti! USB/ISO'yu çıkar ve bilgisayarı yeniden başlat."
read -r x
NURDOSYA_nur_kur

cat > $A/usr/local/bin/nur-android-kur <<'NURDOSYA_nur_android_kur'
#!/bin/bash
# NurOS Android (Waydroid) kurulumu. Kurulu sistemde çalıştır, internet gerekir.
# Arch'ta Waydroid resmi depoda yok (AUR), binder için linux-zen çekirdeği gerekir. Deneysel.
echo "NurOS Android kurulumu başlıyor (yarım saat sürebilir)..."
sudo pacman -Sy --needed --noconfirm base-devel git linux-zen linux-zen-headers lxc dnsmasq nftables dbus-python python-gobject
mkdir -p "$HOME/aur" && cd "$HOME/aur" || exit 1
for p in libglibutil libgbinder python-gbinder python-pyclip waydroid; do
  rm -rf "$p"
  git clone "https://aur.archlinux.org/$p.git" && (cd "$p" && makepkg -si --noconfirm --needed) \
    || echo "UYARI: $p kurulamadı"
done
[ -d /boot/grub ] && sudo grub-mkconfig -o /boot/grub/grub.cfg
sudo systemctl enable waydroid-container 2>/dev/null
echo
echo "Bitti. Şimdi bilgisayarı yeniden başlat, açılış menüsünde 'Advanced → linux-zen' seç,"
echo "sonra bu komutu çalıştır:  sudo waydroid init"
read -r x
NURDOSYA_nur_android_kur

cat > $A/usr/local/bin/nur-live-user <<'NURDOSYA_nur_live_user'
#!/bin/sh
# Canlı oturum kullanıcısı ve diller (her açılışta, giriş ekranından önce)
id nur >/dev/null 2>&1 || useradd -m -G wheel,audio,video,storage,network -s /bin/bash -c NurOS nur
passwd -d nur >/dev/null 2>&1
locale-gen >/dev/null 2>&1
chown -R nur:nur /home/nur
exit 0
NURDOSYA_nur_live_user

chmod +x $A/usr/local/bin/*
python3 "$W/gfx.py" $A/usr/share/nuros

# ---------- Kısayollar ----------
cat > $A/usr/share/applications/nur-tarayici.desktop <<'E'
[Desktop Entry]
Type=Application
Name=Nur Tarayıcı
Exec=nur-tarayici %u
Icon=/usr/share/nuros/logo-okyanus.png
Categories=Network;WebBrowser;
MimeType=x-scheme-handler/http;x-scheme-handler/https;text/html;
E
cat > $A/usr/share/applications/nur-kur.desktop <<'E'
[Desktop Entry]
Type=Application
Name=NurOS'u Kur
Exec=nur-kur
Icon=/usr/share/nuros/logo-aurora.png
Categories=System;
E
cat > $A/usr/share/applications/nur-android-kur.desktop <<'E'
[Desktop Entry]
Type=Application
Name=Android'i Kur (diske kurduktan sonra)
Exec=nur-android-kur
Terminal=true
Icon=/usr/share/nuros/logo-gunbati.png
Categories=System;
E
cat > $A/usr/share/applications/nur-tema.desktop <<'E'
[Desktop Entry]
Type=Application
Name=NurOS Tema Değiştir
Exec=nur-tema sonraki
Icon=/usr/share/nuros/logo-gece.png
Categories=Settings;
E
cp $A/usr/share/applications/nur-kur.desktop $A/etc/skel/Desktop/
cat > $A/etc/xdg/autostart/nur-ui-kur.desktop <<'E'
[Desktop Entry]
Type=Application
Name=NurOS Arayüz
Exec=nur-ui-kur
OnlyShowIn=KDE;
E
cat > $A/etc/xdg/baloofilerc <<'E'
[Basic Settings]
Indexing-Enabled=false
E
cat > $A/etc/xdg/kxkbrc <<'E'
[Layout]
LayoutList=tr
Use=true
E

# ---------- Kimlik, dil, saat dilimi ----------
cat > $A/etc/os-release <<'E'
NAME="NurOS"
PRETTY_NAME="NurOS"
ID=nuros
ID_LIKE=arch
BUILD_ID=rolling
HOME_URL="https://github.com/abdufindik123-sudo/NurOS"
E
printf 'NurOS \\r (\\l)\n\n' > $A/etc/issue
: > $A/etc/motd
echo nuros > $A/etc/hostname
echo "LANG=tr_TR.UTF-8" > $A/etc/locale.conf
echo "KEYMAP=trq" > $A/etc/vconsole.conf
ln -sf /usr/share/zoneinfo/Europe/Istanbul $A/etc/localtime
cat > $A/etc/locale.gen <<'E'
en_US.UTF-8 UTF-8
tr_TR.UTF-8 UTF-8
de_DE.UTF-8 UTF-8
fr_FR.UTF-8 UTF-8
es_ES.UTF-8 UTF-8
it_IT.UTF-8 UTF-8
pt_BR.UTF-8 UTF-8
ru_RU.UTF-8 UTF-8
uk_UA.UTF-8 UTF-8
pl_PL.UTF-8 UTF-8
nl_NL.UTF-8 UTF-8
ar_SA.UTF-8 UTF-8
fa_IR.UTF-8 UTF-8
hi_IN.UTF-8 UTF-8
zh_CN.UTF-8 UTF-8
ja_JP.UTF-8 UTF-8
ko_KR.UTF-8 UTF-8
az_AZ.UTF-8 UTF-8
E

# ---------- Giriş ekranı ve canlı kullanıcı ----------
cat > $A/etc/sddm.conf.d/nuros.conf <<'E'
[General]
DisplayServer=wayland

[Theme]
Current=breeze
E
cat > $A/etc/sddm.conf.d/autologin-live.conf <<'E'
[Autologin]
User=nur
Session=plasma
Relogin=false
E
cat > $A/usr/share/sddm/themes/breeze/theme.conf.user <<'E'
[General]
type=image
background=/usr/share/nuros/duvar-aurora.jpg
E
echo '%wheel ALL=(ALL:ALL) NOPASSWD: ALL' > $A/etc/sudoers.d/g_wheel
cat > $A/etc/systemd/system/nur-live-user.service <<'E'
[Unit]
Description=NurOS canli kullanici ve diller
Before=display-manager.service
After=local-fs.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/nur-live-user

[Install]
WantedBy=multi-user.target
E
ln -sf /etc/systemd/system/nur-live-user.service $A/etc/systemd/system/multi-user.target.wants/nur-live-user.service
ln -sf /usr/lib/systemd/system/sddm.service $A/etc/systemd/system/display-manager.service
ln -sf /usr/lib/systemd/system/NetworkManager.service $A/etc/systemd/system/multi-user.target.wants/NetworkManager.service
# releng'in kendi ağ servisleri NetworkManager ile çakışmasın
find $A/etc/systemd -name 'systemd-networkd*' -o -name 'systemd-resolved*' -o -name 'iwd*' | xargs -r rm -rf

# ---------- Paketler ----------
cat >> $P/packages.x86_64 <<'E'

plasma-desktop
plasma-workspace
plasma-nm
plasma-pa
powerdevil
bluedevil
kscreen
systemsettings
kwin
kde-gtk-config
breeze-gtk
xdg-desktop-portal-kde
sddm
konsole
dolphin
ark
spectacle
kdialog
qt6-wayland
xorg-xwayland
mesa
pipewire
pipewire-pulse
pipewire-alsa
wireplumber
networkmanager
wpa_supplicant
noto-fonts
noto-fonts-cjk
noto-fonts-emoji
ttf-dejavu
python-pyqt6
python-pyqt6-webengine
sudo
rsync
gptfdisk
dosfstools
e2fsprogs
grub
efibootmgr
E

# ---------- ISO adı, izinler, açılış menüsü ----------
sed -i 's/^iso_name=.*/iso_name="nuros"/; s/^iso_label=.*/iso_label="NUROS"/; s/^iso_publisher=.*/iso_publisher="NurOS"/; s/^iso_application=.*/iso_application="NurOS Live"/' $P/profiledef.sh
cat >> $P/profiledef.sh <<'E'

file_permissions+=(
  ["/usr/local/bin/nur-island"]="0:0:755"
  ["/usr/local/bin/nur-tema"]="0:0:755"
  ["/usr/local/bin/nur-ui-kur"]="0:0:755"
  ["/usr/local/bin/nur-tarayici"]="0:0:755"
  ["/usr/local/bin/nur-kur"]="0:0:755"
  ["/usr/local/bin/nur-android-kur"]="0:0:755"
  ["/usr/local/bin/nur-live-user"]="0:0:755"
  ["/etc/skel/Desktop/nur-kur.desktop"]="0:0:755"
  ["/etc/sudoers.d/g_wheel"]="0:0:440"
)
E
find $P/syslinux $P/grub $P/efiboot -type f 2>/dev/null | while read -r f; do
  case "$f" in
    *.png)
      python3 - "$f" "$W" <<'PYS'
import sys
sys.path.insert(0, sys.argv[2])
import gfx
from PIL import Image
w, h = Image.open(sys.argv[1]).size
gfx.duvar_logolu(gfx.TEMALAR[0], w, h).save(sys.argv[1])
PYS
      ;;
    *) sed -i 's/Arch Linux install medium/NurOS Live/g; s/Arch Linux/NurOS/g' "$f" 2>/dev/null || true ;;
  esac
done

# ---------- Derle ----------
mkarchiso -v -w /tmp/arch-work -o "$W/out" $P
ISO=$(find "$W/out" -name '*.iso' | head -1)
[ -n "$ISO" ] || { echo "HATA: ISO bulunamadı"; ls -R "$W/out" | head; exit 1; }
cp "$ISO" "$W/NurOS.iso"
echo "Hazır: $W/NurOS.iso"
