#!/usr/bin/env bash
# backup.sh - Orkestrator pembuatan arsip & manifest SIAKAD (Anggota 2)
# Pemakaian : backup.sh [sumber] [tujuan]
# Exit      : 0=sukses, 1=error umum, 2=input/validasi gagal, 3=tujuan/IO gagal, 4=checksum gagal, 6=terkunci

set -u

NAMA="backup.sh"
DIR_SKRIP="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="${LOG_FILE:-$DIR_SKRIP/../output/backup.log}"

# Semua log dikirim ke stderr (&2) dan file log agar stdout bersih khusus path arsip
log() {
  local level="$1"; shift
  local baris
  baris="$(date '+%Y-%m-%d %H:%M:%S') [$level] [$NAMA] $*"
  echo "$baris" >&2
  mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
  echo "$baris" >> "$LOG_FILE" 2>/dev/null || true
}

# Format baru laporan.sh: <BERHASIL|GAGAL> <exit_status> <arsip_atau_-> <status_verifikasi> <keterangan>
catat_laporan() {
  local status="$1" kode="$2" arsip="$3" status_ver="$4" ket="$5"
  local target_arsip="${arsip:-"-"}"
  if [ -x "$DIR_SKRIP/laporan.sh" ]; then
    "$DIR_SKRIP/laporan.sh" "$status" "$kode" "$target_arsip" "$status_ver" "$ket" >&2 || \
      log WARN "gagal mencatat ke laporan.sh (kode utama tetap $kode)"
  fi
}

# 1. Hitung path default & cek jumlah argumen
if [ "$#" -gt 2 ]; then
  log ERROR "jumlah parameter salah: diterima $#, maksimal 2 (exit 2)"
  catat_laporan "GAGAL" 2 "-" "BELUM DIJALANKAN" "jumlah parameter salah"
  exit 2
fi

SUMBER="${1:-$HOME/pso-data/sumber}"
TUJUAN="${2:-$HOME/pso-data/backup}"

# 2. Panggil validasi.sh (Anggota 1)
"$DIR_SKRIP/validasi.sh" "$SUMBER" "$TUJUAN" >&2
RC_VAL=$?
if [ "$RC_VAL" -ne 0 ]; then
  log ERROR "validasi gagal dengan kode $RC_VAL"
  catat_laporan "GAGAL" "$RC_VAL" "-" "BELUM DIJALANKAN" "validasi input gagal"
  exit "$RC_VAL"
fi

# 3. Ambil lock (Anggota 5)
if [ -f "$DIR_SKRIP/lock.sh" ]; then
  # shellcheck source=/dev/null
  source "$DIR_SKRIP/lock.sh"

  if ambil_lock >&2; then
    :
  else
    RC_LOCK=$?
    catat_laporan "GAGAL" "$RC_LOCK" "-" "BELUM DIJALANKAN" "gagal mengambil lock"
    exit "$RC_LOCK"
  fi
else
  log ERROR "modul lock.sh tidak ditemukan (exit 1)"
  exit 1
fi

# 4. Cek izin tulis tujuan & buat arsip + manifest secara atomik
if [ ! -w "$TUJUAN" ] || [ ! -x "$TUJUAN" ]; then
  log ERROR "tujuan tidak dapat ditulis: $TUJUAN (exit 3)"
  catat_laporan "GAGAL" 3 "-" "BELUM DIJALANKAN" "tujuan tidak dapat ditulis"
  exit 3
fi

umask 077

TMP_DIR="$(mktemp -d "$TUJUAN/.tmp_backup.XXXXXX" 2>/dev/null)"
if [ -z "$TMP_DIR" ] || [ ! -d "$TMP_DIR" ]; then
  log ERROR "gagal membuat direktori sementara di $TUJUAN (exit 3)"
  catat_laporan "GAGAL" 3 "-" "BELUM DIJALANKAN" "gagal membuat direktori sementara"
  exit 3
fi

cleanup() {
  [ -n "${TMP_DIR:-}" ] && [ -d "$TMP_DIR" ] && rm -rf "$TMP_DIR"
}
trap cleanup EXIT

TIMESTAMP="$(date '+%Y%m%d_%H%M%S')"
ID_BACKUP="${TMP_DIR##*.}"
NAMA_ARSIP="backup_siakad_${TIMESTAMP}_${ID_BACKUP}.tar.gz"

TMP_ARSIP="$TMP_DIR/$NAMA_ARSIP"
TMP_MANIFEST="$TMP_DIR/${NAMA_ARSIP}.sha256"

mapfile -t ITEM_SUMBER < <(ls -A "$SUMBER")
if ! tar -czf "$TMP_ARSIP" -C "$SUMBER" "${ITEM_SUMBER[@]}" 2>/dev/null; then
  log ERROR "gagal membuat arsip tar di $TMP_ARSIP (exit 3)"
  catat_laporan "GAGAL" 3 "-" "BELUM DIJALANKAN" "gagal kompresi tar"
  exit 3
fi

# Buat manifest dari dalam TMP_DIR agar hanya berisi nama file tanpa path folder
if ! (cd "$TMP_DIR" && sha256sum "$NAMA_ARSIP" > "${NAMA_ARSIP}.sha256"); then
  log ERROR "gagal membuat manifest sha256 (exit 3)"
  catat_laporan "GAGAL" 3 "-" "BELUM DIJALANKAN" "gagal membuat manifest"
  exit 3
fi

# Pindahkan hasil ke direktori tujuan final
ARSIP_FINAL="$TUJUAN/$NAMA_ARSIP"
MANIFEST_FINAL="$TUJUAN/${NAMA_ARSIP}.sha256"

if ! ln -T -- "$TMP_MANIFEST" "$MANIFEST_FINAL"; then
  log ERROR "gagal menyimpan manifest di $TUJUAN (exit 3)"
  catat_laporan "GAGAL" 3 "-" "BELUM DIJALANKAN" "gagal menyimpan manifest"
  exit 3
fi

if ! ln -T -- "$TMP_ARSIP" "$ARSIP_FINAL"; then
  rm -f -- "$MANIFEST_FINAL"
  log ERROR "gagal menyimpan arsip di $TUJUAN (exit 3)"
  catat_laporan "GAGAL" 3 "-" "BELUM DIJALANKAN" "gagal menyimpan arsip"
  exit 3
fi

# 5. Panggil verifikasi.sh (Anggota 3)
"$DIR_SKRIP/verifikasi.sh" "$ARSIP_FINAL" "$MANIFEST_FINAL" >&2
RC_VER=$?
if [ "$RC_VER" -ne 0 ]; then
  log ERROR "verifikasi pasca-backup gagal dengan kode $RC_VER"
  catat_laporan "GAGAL" "$RC_VER" "$ARSIP_FINAL" "GAGAL" "checksum tidak cocok"
  exit "$RC_VER"
fi

# 6. Catat laporan sukses & keluarkan path arsip ke stdout
UKURAN="$(du -h "$ARSIP_FINAL" | cut -f1)"
log INFO "Arsip dan manifest berhasil dibuat & terverifikasi: $ARSIP_FINAL ($UKURAN)"
catat_laporan "BERHASIL" 0 "$ARSIP_FINAL" "COCOK" "backup dan verifikasi selesai"

echo "$ARSIP_FINAL"
exit 0
