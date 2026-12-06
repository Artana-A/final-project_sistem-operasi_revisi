#!/usr/bin/env bash
# restore.sh - Pemulihan data dari arsip backup (Anggota 4 - Tracy)
# Pemakaian: restore.sh <file_arsip.tar.gz> [folder_tujuan]
#            folder_tujuan default: ~/pso-data/restore_test
# Exit: 0 = berhasil
#       1 = kegagalan operasional (mis. verifikasi.sh tidak ada)
#       2 = argumen/arsip tidak valid
#       3 = tujuan tidak dapat ditulis
#       5 = restore ditolak (integritas/keterbacaan gagal) atau ekstrak gagal

NAMA="restore.sh"
DIR_SKRIP="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="${LOG_FILE:-$DIR_SKRIP/../output/backup.log}"

# Catat pesan ke layar dan ke log
log() {
  local level="$1"; shift
  local baris
  baris="$(date '+%Y-%m-%d %H:%M:%S') [$level] [$NAMA] $*"
  if [ "$level" = "ERROR" ]; then echo "$baris" >&2; else echo "$baris"; fi
  mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null
  echo "$baris" >> "$LOG_FILE" 2>/dev/null
}

# gagal <kode_exit> <pesan>
gagal() {
  local kode="$1"; shift
  log ERROR "$* (exit $kode)"
  exit "$kode"
}

#---- 1. Validasi parameter
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
  echo "Pemakaian: $0 <file_arsip.tar.gz> [folder_tujuan]" >&2
  gagal 2 "Jumlah parameter salah: diterima $#, seharusnya 1 atau 2"
fi

ARSIP="$1"
TUJUAN="${2:-$HOME/pso-data/restore_test}"

[ -n "$ARSIP" ] || gagal 2 "parameter arsip kosong"
[ -e "$ARSIP" ] || gagal 2 "arsip tidak ditemukan: $ARSIP"
[ -f "$ARSIP" ] || gagal 2 "arsip bukan file: $ARSIP"

#---- 2. Verifikasi arsip SEBELUM restore (lewat verifikasi.sh milik A3)
NAMA_ARSIP="$(basename "$ARSIP")"
VERIFIKASI="$DIR_SKRIP/verifikasi.sh"

[ -x "$VERIFIKASI" ] || gagal 1 "verifikasi.sh tidak ditemukan atau tidak dapat dijalankan: $VERIFIKASI"

"$VERIFIKASI" "$ARSIP"
KODE_VERIF=$?
case "$KODE_VERIF" in
  0) ;;
  4) gagal 5 "Checksum tidak cocok, arsip rusak/berubah, restore ditolak: $NAMA_ARSIP" ;;
  2) gagal 5 "File checksum tidak tersedia, restore ditolak: $NAMA_ARSIP" ;;
  *) gagal 5 "Verifikasi gagal (kode $KODE_VERIF), restore ditolak: $NAMA_ARSIP" ;;
esac

if ! tar -tzf "$ARSIP" >/dev/null 2>&1; then
  gagal 5 "Isi arsip tidak bisa dibaca, restore ditolak: $NAMA_ARSIP"
fi

#---- 3. Cek folder tujuan
TUJUAN="${TUJUAN%/}"
[ -n "$TUJUAN" ] || gagal 3 "Tujuan restore tidak valid"

if [ -e "$TUJUAN" ] || [ -L "$TUJUAN" ]; then
  if [ -L "$TUJUAN" ] || [ ! -d "$TUJUAN" ] ||
     [ ! -r "$TUJUAN" ] || [ ! -w "$TUJUAN" ] || [ ! -x "$TUJUAN" ]; then
    gagal 3 "Tujuan tidak dapat digunakan: $TUJUAN"
  fi

  ISI_TUJUAN=$(ls -A -- "$TUJUAN") ||
    gagal 3 "Tujuan tidak dapat diperiksa: $TUJUAN"
  [ -z "$ISI_TUJUAN" ] || gagal 3 "Tujuan restore harus kosong: $TUJUAN"
fi

INDUK_TUJUAN=$(dirname -- "$TUJUAN")
mkdir -p -- "$INDUK_TUJUAN" 2>/dev/null ||
  gagal 3 "Folder induk tujuan tidak dapat dibuat: $INDUK_TUJUAN"

#---- 4. Ekstrak sementara, lalu pindahkan hasil
TMP_RESTORE=$(mktemp -d -- "$INDUK_TUJUAN/.tmp_restore.XXXXXX") ||
  gagal 3 "Folder sementara tidak dapat dibuat di: $INDUK_TUJUAN"
trap 'rm -rf -- "$TMP_RESTORE"' EXIT

tar -xzf "$ARSIP" -C "$TMP_RESTORE" ||
  gagal 5 "Proses ekstrak gagal: $NAMA_ARSIP"

mv -T -- "$TMP_RESTORE" "$TUJUAN" ||
  gagal 3 "Hasil restore tidak dapat dipindahkan ke: $TUJUAN"

trap - EXIT
log INFO "Restore OK: arsip=$NAMA_ARSIP tujuan=$TUJUAN"
exit 0
