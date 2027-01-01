# ZYROX MUSIC

Aplikasi web prototaip muzik dengan UI original yang diinspirasikan oleh aliran UX pemain muzik moden seperti Auvalys: Home, quick access, mood shelves, mini-player, halaman Now Playing dan tab Lyrics/Queue/About.

## Keperluan
- Python 3.10+
- Sambungan internet

## Pasang
```bash
python -m venv .venv
# Windows:
.venv\\Scripts\\activate
# macOS/Linux:
source .venv/bin/activate
pip install -r requirements.txt
```

## Jalankan
```bash
# Tetapkan secret sendiri sebelum deploy:
# macOS/Linux: export ZYROX_SECRET="secret-random-yang-panjang"
# Windows PowerShell: $env:ZYROX_SECRET="secret-random-yang-panjang"
uvicorn server:app --reload
```
Buka http://127.0.0.1:8000

## Backend
- `ytmusicapi` untuk mencari metadata lagu.
- `yt-dlp` untuk mendapatkan URL audio sementara.
- FastAPI untuk endpoint API dan login/signup.

## Nota
- `ytmusicapi` bukan API rasmi Google dan boleh berubah.
- Gunakan hanya kandungan yang anda mempunyai hak/keizinan untuk strim; patuhi terma platform dan undang-undang hak cipta.
- URL stream boleh tamat tempoh. Pemutaran juga bergantung pada format, CORS dan rangkaian.
- Login demo ini belum sesuai untuk production. Tambah HTTPS, secret kuat, rate limiting, pengesahan email, reset password dan database production sebelum pelancaran awam.
- Reka bentuk ini diinspirasikan oleh corak pengalaman pengguna pemain muzik, bukan salinan aset, kod, atau identiti Auvalys.
