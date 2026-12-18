#!/usr/bin/env bash
# Installer otomatis untuk FgsiDev/obscura: mendeteksi Termux / Linux dan arsitekturnya.
#
#   curl -fsSL https://raw.githubusercontent.com/FgsiDev/obscura/main/install.sh | bash
#
# Variabel opsional:
#   VERSION=v0.2.9-fgsi.1   pasang tag tertentu (default: latest)
#   INSTALL_DIR=/opt/bin    folder tujuan (default: otomatis)
#   DRY_RUN=1               hanya tampilkan hasil deteksi, tanpa mengunduh
set -euo pipefail

REPO="${OBSCURA_REPO:-FgsiDev/obscura}"
VERSION="${VERSION:-latest}"

die()  { echo "error: $*" >&2; exit 1; }
warn() { echo "peringatan: $*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }

# ---------- deteksi platform ----------
termux=0
if [ -n "${TERMUX_VERSION:-}" ] || [[ "${PREFIX:-}" == *com.termux* ]] || [ "$(uname -o 2>/dev/null || true)" = "Android" ]; then
  termux=1
fi

machine="$(uname -m)"
case "$machine" in
  x86_64|amd64)  arch="x86_64" ;;
  aarch64|arm64) arch="aarch64" ;;
  armv7*|armv8l|arm|i386|i486|i586|i686)
    die "arsitektur 32-bit ($machine) tidak didukung. Butuh sistem 64-bit (x86_64 atau aarch64)." ;;
  *) die "arsitektur tidak dikenal: $machine" ;;
esac

if [ "$termux" = 1 ]; then
  [ "$arch" = "aarch64" ] || die "Termux hanya didukung di ARM64 (aarch64), terdeteksi: $machine"
  asset="obscura-aarch64-termux-fgsi"
  default_dir="${PREFIX:-/data/data/com.termux/files/usr}/bin"
  label="Termux (Android) aarch64"
else
  [ "$(uname -s)" = "Linux" ] || die "OS $(uname -s) tidak dibuild di fork ini. Pakai rilis upstream: https://github.com/h4ckf0r0day/obscura/releases"
  if have ldd && ldd --version 2>&1 | grep -qi musl; then
    die "libc musl (Alpine) tidak didukung. Binary dibuild untuk glibc 2.35+."
  fi
  if have ldd; then
    glibc="$(ldd --version 2>&1 | head -n1 | grep -oE '[0-9]+\.[0-9]+$' || true)"
    if [ -n "$glibc" ] && [ "$(printf '%s\n2.35\n' "$glibc" | sort -V | head -n1)" != "2.35" ]; then
      warn "glibc $glibc lebih lama dari 2.35, binary mungkin tidak jalan."
    fi
  fi
  asset="obscura-${arch}-linux-fgsi"
  if [ "$(id -u)" = "0" ]; then default_dir="/usr/local/bin"; else default_dir="$HOME/.local/bin"; fi
  label="Linux $arch"
fi

dest="${INSTALL_DIR:-$default_dir}"

if [ "$VERSION" = "latest" ]; then
  base="https://github.com/$REPO/releases/latest/download"
else
  base="https://github.com/$REPO/releases/download/$VERSION"
fi

echo "Platform : $label"
echo "Arsip    : $asset.tar.gz ($VERSION)"
echo "Tujuan   : $dest"

if [ "${DRY_RUN:-0}" = "1" ]; then
  echo "DRY_RUN: tidak ada yang diunduh."
  exit 0
fi

# ---------- alat yang dibutuhkan ----------
if [ "$termux" = 1 ] && ! have curl && ! have wget; then
  pkg install -y curl
fi
have tar || die "tar tidak ditemukan"
if have curl; then
  fetch() { curl -fL --retry 3 -o "$2" "$1"; }
elif have wget; then
  fetch() { wget -q -O "$2" "$1"; }
else
  die "butuh curl atau wget"
fi
if have sha256sum; then
  sha_check() { sha256sum -c "$1"; }
elif have shasum; then
  sha_check() { shasum -a 256 -c "$1"; }
else
  die "sha256sum tidak ditemukan"
fi

# ---------- unduh & verifikasi ----------
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

fetch "$base/$asset.tar.gz" "$asset.tar.gz" || die "gagal mengunduh $asset.tar.gz (belum ada rilis untuk platform ini?)"
fetch "$base/$asset.tar.gz.sha256" "$asset.tar.gz.sha256" || die "gagal mengunduh file sha256"
sha_check "$asset.tar.gz.sha256" >/dev/null || die "checksum tidak cocok, instalasi dibatalkan"
echo "Checksum : OK"

tar xzf "$asset.tar.gz"
[ -f obscura ] && [ -f obscura-worker ] || die "isi arsip tidak lengkap"

# ---------- pasang ----------
mkdir -p "$dest" || die "tidak bisa membuat $dest (coba jalankan sebagai root atau set INSTALL_DIR)"
for f in obscura obscura-worker; do
  # salin lalu mv, supaya binary yang sedang berjalan tidak bikin "Text file busy"
  cp "$f" "$dest/.$f.new"
  chmod 755 "$dest/.$f.new"
  mv -f "$dest/.$f.new" "$dest/$f"
done

echo "Terpasang: $dest/obscura"
"$dest/obscura" --version || warn "binary terpasang tapi gagal dijalankan"

case ":$PATH:" in
  *":$dest:"*) ;;
  *) echo "Catatan  : $dest belum ada di PATH. Tambahkan: export PATH=\"$dest:\$PATH\"" ;;
esac
echo "Jika obscura sedang berjalan, restart agar versi baru dipakai."
