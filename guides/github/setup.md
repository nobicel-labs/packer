## Create Organization

Persiapan pertama adalah membuat organisasi di github.  Klik foto user pada bagian atas, kemudian plih menu organisasi.  Klik tombol new organization, gunakan documentasi resmi dari github. [dokumetasi](https://docs.github.com/en/organizations/collaborating-with-groups-in-organizations/creating-a-new-organization-from-scratch) 


## Generate Token
Untuk proses deployment kita membutuhkan dua jenis token. Token yang kita butuhkan di jelaskan pada tabel di bawah ini.

| Name       | Platform | Description                                                                                                                |
| ---------- | -------- | -------------------------------------------------------------------------------------------------------------------------- |
| BOTS_TOKEN | Telegram | `BOTS_TOKEN` adalah token telegram bot yang digunakan untuk autorisasi akses pesan                                         |
| ROOT_CHATS | Telegram | `ROOT_CHATS` adalah chat_id dari administor dalam group package maintener.                                                 |
| TEAM_CHATS | Telegram | `TEAM_CHATS` adalah chat_id dari group telegram package manintener                                                         |
| ORGZ_TOKEN | Github   | `ORGZ_TOKEN` adalah token github yang digunakan oleh aplikasi untuk mengelola organisasi yang berisikan repository package |
### Telegram

Sekarang kita akan mempersiapkan telegram sebagai destinasi reporting proses automasi building package. Yang pertama adalah membuat bot.

#### Pembuatan Bot
1. Buka telegram dan dalam kolom pencarian ketikan `BotFather`
2. Pada kolom `Chats and Contact` klik akun `BotFather`
3. Selanjutnya anda akan di arahkan kepada kolom chat, pada kolom tersebut ketikan `/newbot`
4. saat pesan sudah di balas, pada kolom chat masukan nama bot yang ingin anda gunakan.
5. Akan ada balasan dari BotFather, setelah itu ketikan username dari bot anda, untuk akun yang gratis username harus berakhiran `bot`, dalam membuat akun `bot` pastikan anda hanya menggunakan *underscore* sebagai pengganti spasi. contoh pemberian nama bot, `yuzardi_bot`
6. Setelah itu bot akan membalas  dan  copy semua angka acara di bawah tulisan `Use this token to access the HTTP API:`. Huruf dan angka dibawah tulisan tersebut biasanya di sebut sebagai `Telegram Bot Token`. Telegram Bot Token adalah kunci yang bisa digunakan untuk berhubungan dengam bot
7. Simpan kunci ini didalam password manager anda, karena akan kita gunakan nanti.

#### Mendapatkan Chat ID

Untuk mendapatkan chat id. Buka link berikut di dalam browser.

```
https://api.telegram.org/bot<YOUR_BOT_TOKEN>/getUpdates
```

Ganti `<YOUR_BOT_TOKEN` dengan Telegram  Bot Token yang kita dapatkan pada seksi pembuatan bot di langkah ke enam. Tampilanya kira kira sperti ini:

```
ok:true
result:[]
```

Saat ini chat id masih kosong, nantinya chat id akan mengisi  kolom result.

##### Mendapatkan `ROOT_CHATS` ID 

Untuk mendapatkan chat id Stakeholder. Buka kembali bot di telegram, dengan mencari nama bot di kolom pencarian. gunakan username bot untuk melakukan pencarian. Dari contoh langkah sebelumnya, saya membuat bot dengan nama `yuzardi_bot` sehingga saya mencari bot dengan keyword `yuzardi_bot`. 

Selanjutnya buat sebuah pesan dengan mention nama bot, didalam bot tersebut dengan format sebagai berikut . Dari keterangan resemi seharusnya tidak perlu, namun dalam beberapa percobaan dengan mention nama bot chat id lebih mudah dilakukan:

```
/start
```

```
helo @yuzard_bot
```

Selanjutnya kembali ke browser dan refresh browser. jika hasilnya tampilannya masih seperti ini

```
ok:true
result:[]
```

maka ulangi proses chat dengan bot dan refresh kembali browser. Ulangi langkah tersebut sampai tampilan dari situs `https://api.telegram.org/` berubah menjadi seperti ini:

```
ok:true
result":
	update_id:23542346774568,
    message:
	    message_id:1,
	    from:
		    id":12423677,
		    "is_bot":false,
		    "first_name":"Morning",
		    "last_name":"Star",
		    "username":"getenvi",
		    "language_code":"en"
		chat:
		   id":203576246,
		   first_name:Morning,
		   last_name:Star,
		   username:getenvi,
		   type:private,
		date:1796559734
		text":"/start"
		entities:
			0
				offset:0
				length:6
				type:bot_command
```

dari hasil tessebut, ambil value dari 

```
		chat:
		   id":203576246,
```

angka `203576246` adalah id chat untuk `ROOT_CHATS`. Simpan `ROOT_CHATS` didalam password manager anda untuk digunakan kemudian/

##### Mendapatkan `TEAM_CHATS` ID 

Berbeda dengan `ROOT_CHAT`, untuk mendapatkan `TEAM_CHATS` kita harus mendaftarkan Bot ke dalam Group Telegram  package maintener. 

Bukan telegram Pilih salah satu group dimana Bot akan di dafarkan, atau buat satu group baru jika belum ada. [Documentation](https://telegram.org/tour/groups)
1. Masuk Kedalam group setting, kemudian pilih member. Dan tambah user baru dengan klik tombol gambara user dengan tanda plus.  Pada kolom search, masukan username bot yang dibuat sebelumnya dan add sebagai member group.
2. Setelah itu kita mulai lagi dengan membuat pesan dumy, seperti langkah sebelumnya dengan memulai percakapan dengan bot.  Cukup ketikan pesan biasa dengan mention ke bot yang baru di daftarkan degan contoh sebagai berikut  `helo @yuzardi_bot`
3. Kembali ke browser dengan alamat `https://api.telegram.org/`. harusnya sekarang result sudah dua, yang mana sebelumnya satu. 
4. Ambil chat_id dari result kedua, degan menggunakan langkah yang sama dengan sebelumnya.

 
### Github

#### Generate Token

Kita memerlukan akun github untuk mebuat `ORGZ_TOKEN`. Jika belum mempunyai akun github silhakan daftar terlebih dahulu. Setelah itu, untuk bisa berjalan aplikasi ini mebutuhkan organisasi. Buat orgisasi di github dengan dokumentasi berikut.[Dokumentasi](https://docs.github.com/en/organizations/collaborating-with-groups-in-organizations/creating-a-new-organization-from-scratch)

Setelah organisasi terbuat, maka buat token dengan memilih tombol akun yang ada di bagian kanan paling atas, disitu pilih `settings`. Pada menu  sebelah kiri, pilih `Developer Settings`.  Klik menu Personal Access tokens pada menu sidebar sebelah kiri dan pilih `Fine-grained tokens`.  Klik tombol `Generate New Tokens` .

Isikan kolom *Token Name* dan *Description* sesuai dengan kebutuhan. Pada kolom *Resource Owner*  pilih organisasi yang telah di buat. Pada kolom *Expiration* pilih waktu aktiv token. Sedangkan dalam option `Repository Access`  pilih `All Repositories`.  Pada kolom *permision* klik tombol `add permision` , berikut permision yang dibutuhkan 

| Permission | Value          |
| ---------- | -------------- |
| Actions    | Read and Write |
| Content    | Read and Write |
|            |                |
Lalu generate token . Copy string yang terdapat `github_pat_` kedalam password manager, string ini yang akan kita gunakan sebagai `ORGZ_TOKEN` .Token ini hanya bisa ditampilkan sekali, jadi jangan lupa simpan kedalam tempat yang aman.

#### Setup Environment

Selanjutnya kita akan mengkonfigurasi organisasi. Untuk konfigurasi organsasi, pilih menu user yang berada di kanan paling atas, biasanya berupa photo profile. selanjut ambil menu `Organizationz`. dalam halaman tesebut pilih organsasi yang tadi dibuat. 

Pada halaman organisasi, pilih menu `Settings` pada tab bagian atas. Pada bilah sidebar di section `Code, planning, and automation`, pilih menu  Actions -> General.  Pada section *## Workflow permissions*, ubah seting menjadi `Read and Write permission` dan checklist `Allow GitHub Actions to create and approve pull requests`.


#### Setup Token

kembali ke menu sidebar di sebelah kiri, cari section *Security and quality* lalu plih menu Secret and Variables ->  Actions. Didalam halaman tersebut kita masukan token yang telah kita generate sebelumnya. token yang akan kita input adalah  `BOTS_TOKEN`, `ROOT_CHATS`, `TEAM_CHATS` dan `ORGZ_TOKEN`. 

untuk membuat token, klik tombol `New oranization secret`. Iiskan kolom *Name* dengan nama Token, Seperti `BOTS_TOKEN` atau yang lain, sedangkan `value ` di isi dengan value yang sesuai dengan Name. 




 


## Team

Buat team dengan nama 'devpack'

