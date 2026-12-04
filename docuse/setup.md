# Setup Procedure

## Prepare GitToken

Untuk build app pada repository di seluruh organisasi kita akan menggunakan secret `${{ secrets.PACK_TOKEN }}`, cara paling aman dan minim hak akses adalah membuat **Fine-grained Personal Access Token (PAT)** (atau **GitHub App** jika ingin tanpa ketergantungan akun pribadi).

### Langkah Membuat Fine-grained PAT (`PACK_TOKEN`)

1. Buka **GitHub -> Settings** (klik foto profil pojok kanan atas) -> **Developer settings** (di menu kiri bawah).
2. Pilih **Personal access tokens** -> **Fine-grained tokens** -> klik **Generate new token**.
3. Isi detail token:
* **Token name:** misalnya `org-make-yaml-scanner`.
* **Expiration:** pilih masa berlaku sesuai kebutuhan (misalnya 30/90 hari atau custom).
* **Resource owner:** pilih **nama organisasi** yang ingin di-scan (pastikan organisasi mengizinkan Fine-grained PAT; jika terkunci/menunggu persetujuan admin org, ajukan approval).

4. Atur **Repository access**:
* Pilih **All repositories** di organisasi tersebut agar scan mencakup semua repo.

5. Atur **Permissions** -> **Repository permissions**:
* **Contents:** set ke **Read and write**
* Biarkan izin lain tetap **No access**.

6. Klik **Generate token**, lalu **salin token** segera (token hanya ditampilkan sekali).

### Menyimpan Token ke GitHub Actions Secret

1. Simpan Secret di level Organisasi (opsional): Jika beberapa repo dalam organisasi memakai PACK_TOKEN, simpan token tersebut di Organization Settings -> Secrets and variables -> Actions agar tidak perlu input ulang per repo.
2. Branch Protection / Rulesets: Jika repo tujuan build memiliki aturan perlindungan branch (misalnya pada main), pastikan akun pemilik token masuk dalam daftar pengecualian (bypass list) atau push ke branch/release khusus agar git push dan pembuatan release tidak ditolak.


### Catatan Keamanan & Alternatif

* **Jangan hardcode token** di file `.yml` atau commit ke repository.
* Jika organisasi menolak Fine-grained PAT atau kamu ingin token tidak terikat ke akun user tertentu, gunakan **GitHub App** yang di-install ke organisasi dengan permission **Contents: Read-only**, lalu generate installation access token di workflow.
