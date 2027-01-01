# ZYROX MUSIC — GitHub + Vercel + Render

Frontend static HTML/CSS/JS deploy ke Vercel. Backend FastAPI (`ytmusicapi` + `yt-dlp`) deploy berasingan ke Render.

## 1. GitHub
Cipta repository `zyrox-music`, kemudian upload semua fail dalam folder ini ke root repository:
`index.html`, `config.js`, `vercel.json`, `server.py`, `requirements.txt`, `README.md`.

## 2. Deploy backend ke Render
1. Render → New → Web Service → connect repo GitHub.
2. Build Command: `pip install -r requirements.txt`
3. Start Command: `uvicorn server:app --host 0.0.0.0 --port $PORT`
4. Environment Variables:
   - `ZYROX_SECRET` = secret rawak panjang.
   - `CORS_ORIGINS` = URL Vercel anda, contoh `https://zyrox-music.vercel.app`.
5. Deploy dan salin URL backend, contoh `https://zyrox-api.onrender.com`.

## 3. Deploy frontend ke Vercel
1. Vercel → Add New → Project → Import GitHub repository.
2. Framework Preset: Other; Root Directory: `./`.
3. Deploy.
4. Edit `config.js` dalam GitHub dan tetapkan:
   `window.ZYROX_API_URL = "https://URL-BACKEND-ANDA.onrender.com";`
5. Commit perubahan. Vercel akan deploy semula secara automatik.

## 4. Nota keselamatan dan operasi
- Jangan commit password, secret, token atau database pengguna ke GitHub.
- Tetapkan `ZYROX_SECRET` hanya dalam environment variables Render.
- Login demo ini perlukan pengukuhan sebelum penggunaan awam: HTTPS, email verification, password reset, rate limiting dan pangkalan data production.
- Render Free boleh sleep selepas 15 minit tidak aktif; permintaan pertama selepas tidur mungkin lambat.
- `ytmusicapi` bukan API rasmi Google dan `yt-dlp` boleh berubah mengikut platform. Gunakan hanya kandungan yang anda dibenarkan akses/strim dan patuhi terma platform serta undang-undang hak cipta.
- Projek ini belum dimuat naik ke akaun GitHub atau Vercel anda; langkah di atas perlu dibuat dalam akaun anda.

## Guest access
The login screen includes **Continue as Guest**. It requests a temporary signed guest session from `/api/auth/guest`; no email or password is required and no registered user record is created. Guest sessions use the same API access as signed-in sessions and expire after the configured token lifetime. Local favourites are stored in that browser's local storage.
