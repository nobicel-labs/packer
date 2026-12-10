# Panduan Lengkap Field Input `make-repo.yml` dan Konsekuensinya

Dokumen ini menjelaskan setiap input pada `workflow_dispatch` di `.github/workflows/make-repo.yml`, nilai default-nya, perannya dalam alur batch & `wat-task.yml` (*Coll Down Task*), serta konsekuensi praktis dari setiap pilihan nilai.

---

## 1. `org`
* **Tipe / Wajib:** String, opsional (`required: false`), default `""` (kosong).
* **Fungsi:** Menentukan nama GitHub Organization tujuan pembuatan repository. Jika dikosongkan, sistem otomatis menggunakan `github.repository_owner` (pemilik repository saat ini).
* **Konsekuensi:**
  * **Dikosongkan (`""`):** Otomatis memakai pemilik repo saat ini. Jika repo berada di bawah organization target, ini sangat praktis; tetapi jika repo berada di akun personal atau organization lain, pembuatan repo organisasi akan gagal atau mengarah ke owner yang tidak sesuai.
  * **Diisi nama organization tertentu:** Memaksa seluruh batch dan rantai berikutnya menargetkan organization tersebut (selama `ORG_REPO_TOKEN` memiliki hak akses yang sesuai pada organization tersebut).

---

## 2. `repo_count`
* **Tipe / Wajib:** String angka, wajib (`required: true`), default `"10"`.
* **Fungsi:** Membatasi jumlah maksimal repository yang dibuat dalam satu kali run batch. Nilai `"0"` berarti memproses seluruh sisa daftar paket tanpa batas jumlah per run.
* **Konsekuensi:**
  * **Nilai kecil (`3` – `10`):** Sangat aman terhadap *secondary rate limit* dan deteksi penyalahgunaan (*abuse detection*) GitHub; batch cepat selesai dan memicu siklus *cool-down* lebih teratur.
  * **Nilai besar (`> 20`):** Mempercepat proses secara kasat mata, tetapi meningkatkan risiko terkena pembatasan API GitHub di tengah jalan serta memperbesar kemungkinan batch terpotong oleh `max_runtime_sec`.
  * **Nilai `"0"`:** Memproses semua paket tersisa dalam satu run. Berisiko tinggi memicu rate limit/abuse limit dan menabrak batas waktu job GitHub Actions jika daftar paket sangat panjang.

---

## 3. `target`
* **Tipe / Wajib:** String, wajib (`required: true`), default `"extra"`.
* **Fungsi:** Menentukan daftar paket mana yang digunakan sebagai sumber nama repository (`core`, `extra`, `distro`, `cover` -> `.git/pack/<target>.txt`).
* **Konsekuensi:**
  * **Target sesuai file daftar yang ada:** Batch membaca paket dari daftar tersebut sesuai `start_line`.
  * **Target tidak ditemukan atau file kosong:** Run akan gagal (`exit 1`) sebelum membuat repository atau memicu rantai berikutnya.
  * **Mengganti `target` di tengah rantai:** Jika `start_line` tidak direset ke `"1"`, run berikutnya akan melompati baris awal pada daftar target yang baru.

---

## 4. `start_line`
* **Tipe / Wajib:** String angka (berbasis `1`), opsional (`required: false`), default `"1"`.
* **Fungsi:** Menentukan nomor baris awal (dihitung dari `1`, mengabaikan baris kosong dan komentar `#`) pada file daftar paket.
* **Konsekuensi:**
  * **Nilai `"1"`:** Memulai dari awal daftar paket.
  * **Nilai `> 1`:** Melanjutkan atau melompati baris sebelumnya. Jika diisi lebih besar dari total baris paket, `built` akan bernilai `0` dan rantai otomatis tidak dilanjutkan (`chained="false"`).
  * **Diatur otomatis saat rantai aktif:** Nilai `next_start_line` (`last_line_processed + 1`) diteruskan ke run berikutnya agar tidak membuat ulang paket yang sudah diproses pada batch sebelumnya.

---

## 5. `delay_sec`
* **Tipe / Wajib:** String angka (detik), opsional (`required: false`), default `"6"`.
* **Fungsi:** Memberi jeda tidur (`sleep`) dalam detik setelah setiap repository berhasil dibuat sebelum melanjutkan ke paket berikutnya.
* **Konsekuensi:**
  * **Nilai `>= 5` detik (disarankan `6` detik):** Menjaga ritme request ke GitHub API dan push git tetap wajar sehingga lebih aman dari *secondary rate limit*.
  * **Nilai rendah (`0` – `2` detik):** Mempercepat durasi per batch, tetapi meningkatkan risiko terkena pembatasan sementara dari GitHub saat membuat banyak repository berturut-turut.
  * **Efek ke total durasi:** Semakin besar `repo_count` dan `delay_sec`, semakin lama satu run berlangsung dan semakin dekat ke batas `max_runtime_sec`.

---

## 6. `max_runtime_sec`
* **Tipe / Wajib:** String angka (detik), opsional (`required: false`), default `"420"` (7 menit).
* **Fungsi:** Menetapkan batas waktu eksekusi maksimum loop batch sebelum memutus run secara bersih (`stop_reason="max_runtime_reached"`).
* **Konsekuensi:**
  * **Nilai terukur (misal `420` detik):** Mencegah job mendekati batas timeout GitHub Actions (6 jam pada hosted runner) dan memastikan proses berhenti bersih sehingga status batch, `next_start_line`, dan rantai/notifikasi tetap tercatat.
  * **Nilai terlalu kecil (misal `< 30` detik):** Batch bisa terputus saat baru membuat 0 atau 1 repository saja.
  * **Nilai `"0"`:** Menonaktifkan batas waktu internal script, sehingga run hanya berhenti karena `repo_count`, daftar paket habis, error, atau batas waktu job GitHub Actions.

---

## 7. `cool_down_minutes`
* **Tipe / Wajib:** String angka (menit), opsional (`required: false`), default `"5"`.
* **Fungsi:** Menentukan lama jeda *cool-down* (dalam menit) yang dilewatkan ke `wat-task.yml` (*Coll Down Task*) sebelum men-`dispatch` batch berikutnya pada mode normal.
* **Konsekuensi:**
  * **Saat mode normal (`max_runs="0"`) dan `auto_chain="true"`:** `wat-task.yml` menunggu selama `cool_down_minutes` lalu memicu `make-repo.yml` berikutnya. Ini sangat membantu meredam *rate limit* / *abuse limit* antar-gelombang, dengan konsekuensi total waktu penyelesaian menjadi lebih panjang dan memakan menit workflow untuk job tunggu.
  * **Saat mode uji coba (`max_runs > 0`):** Diabaikan karena mode uji coba dikonfigurasi tanpa jeda *cool-down* (`wait_minutes="0"`) agar pengujian rantai berjalan cepat.

---

## 8. `max_runs`
* **Tipe / Wajib:** String angka, opsional (`required: false`), default `"0"`.
* **Fungsi:** Membatasi jumlah total run/gelombang pada mode uji coba. Begitu `current_run` mencapai `max_runs`, rantai otomatis dimatikan setelah run tersebut selesai.
* **Konsekuensi:**
  * **Nilai `"0"` (mode normal):** Tidak membatasi jumlah rantai run; rantai terus berjalan selama `auto_chain="true"`, masih ada paket yang dibangun, dan belum mencapai akhir daftar atau error.
  * **Nilai `> 0` (mode uji coba, misalnya `"3"`):** Menjalankan maksimal sejumlah `max_runs` gelombang **tanpa cool-down**, dan mematikan rantai otomatis (`auto_chain` menjadi `"false"`, `stop_reason="trial_finished_stopped"`) setelah run ke-`max_runs` selesai sehingga tidak ada run lanjutan yang kebablasan.

---

## 9. `current_run`
* **Tipe / Wajib:** String angka, opsional (`required: false`), default `"1"`.
* **Fungsi:** Menandai nomor urut run yang sedang berjalan saat ini (dimulai dari `"1"`), lalu dinaikkan (`current_run + 1`) pada payload run berikutnya.
* **Konsekuensi:**
  * **Dimulai dari `"1"`:** Memastikan hitungan uji coba terhadap `max_runs` akurat sejak gelombang pertama.
  * **Diisi manual lebih besar atau sama dengan `max_runs` (saat `max_runs > 0`):** Run langsung dianggap berada di batas akhir uji coba dan tidak akan men-`dispatch` gelombang berikutnya.

---

## 10. `auto_chain`
* **Tipe / Wajib:** String `"true"` / `"false"`, opsional (`required: false`), default `"false"`.
* **Fungsi:** Bertindak sebagai saklar izin untuk men-`dispatch` batch berikutnya melalui `wat-task.yml` ketika batch saat ini berhenti karena `repo_count_reached` atau `max_runtime_reached` (dengan `built > 0`).
* **Konsekuensi:**
  * **`"false"` (default):** Aman untuk eksekusi satu kali jalan (*single run*); tidak memicu run berikutnya meskipun masih ada sisa paket.
  * **`"true"`:** Menyalakan rantai otomatis ke `wat-task.yml` untuk batch berikutnya, hingga daftar paket habis, terjadi error (`api_or_git_error`), `built == 0`, atau batas `max_runs` tercapai (yang akan mengubah status rantai menjadi mati).

---

## 11. `fetch_arch_desc`
* **Tipe / Wajib:** String `"true"` / `"false"`, opsional (`required: false`), default `"false"`.
* **Fungsi:** Mengatur apakah deskripsi repository diambil dari `archlinux.org` per paket.
* **Konsekuensi:**
  * **`"false"` (default):** Lebih cepat, lebih stabil, dan menghindari request jaringan eksternal tambahan per paket saat membuat banyak repository.
  * **`"true"`:** Repository mendapatkan deskripsi paket dari `archlinux.org`, tetapi menambah waktu eksekusi per paket dan menambah potensi kegagalan jika permintaan eksternal lambat atau gagal.

---

## 12. `private`
* **Tipe / Wajib:** Boolean (`true` / `false`), opsional, default `false`.
* **Fungsi:** Menentukan apakah repository organisasi yang dibuat bersifat *private* atau *public*.
* **Konsekuensi:**
  * **`false` (default):** Repository dibuat sebagai *public* (terlihat publik sesuai kebijakan organization dan token yang digunakan).
  * **`true`:** Repository dibuat sebagai *private* (diteruskan ke `repo_private_stat`; pastikan organization dan token mendukung pembuatan private repository).

---

## 13. `auto_push`
* **Tipe / Wajib:** Boolean (`true` / `false`), opsional, default `true`.
* **Fungsi:** Menentukan apakah commit hasil kloning template otomatis di-`push` ke repository organisasi yang baru dibuat.
* **Konsekuensi:**
  * **`true` (default):** Repository langsung terisi commit template setelah dibuat; menambah operasi git push dan waktu per repository.
  * **`false`:** Repository dibuat tanpa melakukan push otomatis (diteruskan ke `git_auto_pushing`), sehingga proses per repo lebih ringan tetapi isi repository belum di-push pada langkah ini.

---

## 14. `pool_run_id`
* **Tipe / Wajib:** String, opsional (`required: false`), default `""` (kosong).
* **Fungsi:** ID workflow run dari `pool-pack-name` untuk mengunduh artifact `pool-pack-lists` ke `.git/pack`.
* **Konsekuensi:**
  * **Diisi run ID yang valid dan memiliki artifact `pool-pack-lists`:** Menggunakan daftar paket dari artifact tersebut secara konsisten di seluruh run berantai.
  * **Dikosongkan (`""`):** Jika file `.git/pack/{core,extra,cover}.txt` belum ada, workflow akan menjalankan `pool_pack_getall` secara lokal di dalam job tersebut.
  * **Diisi ID yang salah / artifact sudah kedaluwarsa:** Langkah download artifact akan gagal sebelum batch berjalan.