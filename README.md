# Sistem Operasi Backup dan Pemulihan Data Linux

Proyek Akhir Sistem Operasi dan Praktikum Sistem Operasi, S1 Sistem Informasi, UPN Veteran Jakarta.
Topik: 5A - Otomasi Backup dan Pemulihan Data
Kasus: Pemulihan Web Sistem Informasi Akademik (SIAKAD)

## Anggota
1. Aisyah Putriarta Lenggu (2510512049)
2. Arya Ramadhan Kawi (2510512073)
3. Muhammad Raehansya (2510512127)
4. Shabrina Hikmah Shafiyyah (2510512114)
5. Tracy Grabriella Donda Sitorus (2510512122)

Detail skenario dan kontribusi: lihat [docs/pembagian-tugas.md](docs/pembagian-tugas.md)

## Persiapan

Gunakan Ubuntu dengan Bash, Git, GNU tar, coreutils, diffutils, dan `flock` dari util-linux. Jalankan demo dan pengujian sebagai user biasa agar pengujian izin memberi hasil yang sesuai. Docker diperlukan untuk uji laporan read-only.

```bash
git clone https://github.com/Artana-A/final-project_sistem-operasi_revisi.git
cd final-project_sistem-operasi_revisi
git rev-parse --short HEAD
```

Kalau repo sudah ada di VM, masuk ke foldernya dan jalankan `git pull --ff-only origin main`. Siapkan image sebelum demo. Hilangkan `sudo` jika akunmu sudah bisa mengakses Docker.

```bash
sudo docker info
sudo docker pull alpine:3.20
```

## Menjalankan demo integrasi

Jalankan blok ini dalam Bash dari root repo. Blok berhenti pada tahap yang gagal dan menyimpan data demo di satu direktori sementara. Backup menambahkan laporan ke `output/laporan.txt` agar bisa dibaca skrip Docker.

```bash
(
  set -e
  UJI=$(mktemp -d)
  printf 'Folder demo: %s\n' "$UJI"
  mkdir -p "$UJI/sumber/siakad_dummy" "$UJI/sumber/nginx_dummy" "$UJI/sumber/db" "$UJI/backup"
  printf '%s\n' '<h1>SIAKAD Dummy</h1>' > "$UJI/sumber/siakad_dummy/index.html"
  printf '%s\n' 'server { listen 80; }' > "$UJI/sumber/nginx_dummy/nginx.conf"
  printf '%s\n' 'CREATE TABLE mahasiswa (id INT);' > "$UJI/sumber/db/dump.sql"
  export LOG_FILE="$UJI/backup.log"
  export LOCK_FILE="$UJI/backup.lock"
  export LAPORAN_FILE="$PWD/output/laporan.txt"

  echo '[1] Validasi sumber dan tujuan'
  ./scripts/validasi.sh "$UJI/sumber" "$UJI/backup"

  echo '[2] Backup dan pembuatan manifest'
  ARSIP=$(./scripts/backup.sh "$UJI/sumber" "$UJI/backup")
  ls -l -- "$ARSIP" "$ARSIP.sha256"
  cat -- "$ARSIP.sha256"

  echo '[3] Verifikasi arsip'
  ./scripts/verifikasi.sh "$ARSIP"

  echo '[4] Restore dan bandingkan isi'
  ./scripts/restore.sh "$ARSIP" "$UJI/restore"
  diff -r -- "$UJI/sumber" "$UJI/restore"
  echo 'Exit diff: 0'

  echo '[5] Baca laporan backup dengan Docker'
  tail -n 1 "$LAPORAN_FILE" | grep -F -- "| ${ARSIP##*/} | COCOK |"
  sha256sum -- "$LAPORAN_FILE"
  ./scripts/docker_laporan.sh
  sha256sum -- "$LAPORAN_FILE"
  echo 'LULUS: backup, verifikasi, restore, dan uji Docker selesai.'
)
```

Nama arsip berisi timestamp dan akhiran unik. Restore menerima tujuan baru atau folder kosong dan menolak tujuan berisi data dengan exit `3`. Pada bagian Docker, container harus bisa membaca laporan, percobaan tulis ditolak karena *read-only*, checksum host tetap sama, dan skrip Docker selesai dengan exit `0`.

## Menguji seluruh modul

Jalankan uji dari root repo, satu per satu. A1 memakai data dummy di `~/pso-data`. Skrip setup menulis ulang tiga file contoh pada direktori sumber tersebut, jadi jalankan pada VM pengujian.

```bash
./scripts/setup_data_dummy.sh
bash tests/anggota1_validasi.sh
bash tests/anggota3_verifikasi.sh
bash tests/anggota4_restore.sh
bash tests/anggota5_lock_log_docker.sh
```

| Modul | Cara menilai hasil |
|---|---|
| A1 · Validasi | Input valid menghasilkan `0`. Input atau izin sumber yang tidak valid menghasilkan `2`. |
| A2 · Backup | Jalankan demo di atas untuk kasus positif dan dua kasus manual di bawah untuk penolakan. Panduan tambahan ada di [skenario A2](tests/anggota2_arsip.md). |
| A3 · Verifikasi | Arsip asli menghasilkan `0`. Arsip yang diubah menghasilkan `4`. |
| A4 · Restore | Sebagai user biasa, ringkasan yang diharapkan adalah `9 lulus, 0 gagal`. |
| A5 · Lock, laporan, dan Docker | Tiga skenario lock menghasilkan `0`, `6`, lalu `0`. Cocokkan exit status tiap skenario laporan dengan nilai harapan. Uji Docker menghasilkan `0`. Uji A5 menambahkan entri dummy ke `output/laporan.txt`. |

Skrip A1, A3, dan A5 mencetak exit status per skenario. Cocokkan setiap angka dengan nilai *harapan* di output. Jalankan berurutan karena beberapa skrip memakai path sementara tetap.

### Uji manual A2

Setelah setup data dummy, jalankan blok berikut sebagai user biasa. Exit yang diharapkan adalah `3` untuk tujuan tanpa izin tulis dan `2` untuk sumber yang tidak ada. Kedua pemeriksaan `ls` seharusnya tidak menampilkan file.

```bash
(
  UJI=$(mktemp -d) || exit 1
  printf 'Folder uji A2: %s\n' "$UJI"
  mkdir "$UJI/tujuan-ro" "$UJI/tujuan-kosong" || exit 1
  chmod 500 "$UJI/tujuan-ro" || exit 1
  export LOCK_FILE="$UJI/backup.lock"
  export LOG_FILE="$UJI/backup.log"
  export LAPORAN_FILE="$UJI/laporan.txt"

  ./scripts/backup.sh "$HOME/pso-data/sumber" "$UJI/tujuan-ro"
  echo "Exit tujuan tanpa izin tulis: $?"
  ls -A -- "$UJI/tujuan-ro"
  chmod 700 "$UJI/tujuan-ro"

  ./scripts/backup.sh "$UJI/sumber-tidak-ada" "$UJI/tujuan-kosong"
  echo "Exit sumber tidak ada: $?"
  ls -A -- "$UJI/tujuan-kosong"
  cat -- "$LAPORAN_FILE"
)
```

### Uji integrasi tambahan

- **Lock pada backup aktual.** Siapkan data dummy, lalu jalankan perintah di bawah. `flock` memegang file lock yang sama saat backup berjalan. Harapannya backup keluar `6` dan laporan mencatat `GAGAL`, `exit=6`, serta `BELUM DIJALANKAN`.

  ```bash
  (
    UJI=$(mktemp -d) || exit 1
    mkdir "$UJI/backup" || exit 1
    export LOCK_FILE="$UJI/backup.lock"
    export LOG_FILE="$UJI/backup.log"
    export LAPORAN_FILE="$UJI/laporan.txt"
    flock "$LOCK_FILE" ./scripts/backup.sh "$HOME/pso-data/sumber" "$UJI/backup"
    echo "Exit backup: $?"
    tail -n 1 "$LAPORAN_FILE"
  )
  ```

- **Restore ke folder berisi data.** Gunakan arsip dan manifest dari demo. Buat folder uji berisi satu file penanda, lalu jalankan `./scripts/restore.sh "$ARSIP" "$TUJUAN_UJI"` dengan mengisi kedua variabel di sesi terminalmu. Harapannya exit `3` dan isi file penanda tetap sama.
- **Proteksi dua akun dan pengukuran.** Untuk uji akses, catat hasil dari dua akun dan izin direktori backup. Untuk uji performa, jalankan backup dengan dua ukuran sumber pada VM yang sama dan catat durasi, CPU, Max RSS, dan exit status. Lihat [hasil pengukuran A5](evidence/a5_pengukuran.txt).

## Menyimpan bukti

`scripts/` berisi implementasi, `tests/` berisi skenario uji, dan [`evidence/`](evidence/) menyimpan hasil yang benar-benar dijalankan. Catat hash commit, perintah, output, exit status, dan checksum jika relevan.

Contoh menyimpan keluaran A4 ke file baru sambil tetap menampilkannya di terminal:

```bash
set -o pipefail
HASIL_A4=$(mktemp evidence/a4_restore.XXXXXX.txt)
{ git rev-parse --short HEAD; bash tests/anggota4_restore.sh; } 2>&1 | tee "$HASIL_A4"
echo "Exit uji A4: $?"
```

Untuk membereskan demo, gunakan path direktori sementara yang dicetak saat menjalankan demo. Simpan bukti yang dibutuhkan sebelum menghapus folder uji tersebut. `output/` berisi log dan laporan lokal serta diabaikan Git.
