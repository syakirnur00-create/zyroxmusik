import os, re, sqlite3, hashlib, hmac, secrets, time
from pathlib import Path
from fastapi import FastAPI, HTTPException, Header
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, EmailStr
from ytmusicapi import YTMusic
import yt_dlp

ROOT = Path(__file__).parent
DB = ROOT / "zyrox_users.sqlite3"
SECRET = os.environ.get("ZYROX_SECRET", "CHANGE_THIS_SECRET_BEFORE_DEPLOYMENT")

app = FastAPI(title="ZYROX MUSIC API")
allowed_origins = [x.strip() for x in os.environ.get("CORS_ORIGINS", "*").split(",") if x.strip()]
app.add_middleware(
    CORSMiddleware,
    allow_origins=allowed_origins,
    allow_credentials=False,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
)

def db():
    con = sqlite3.connect(DB)
    con.execute("CREATE TABLE IF NOT EXISTS users (email TEXT PRIMARY KEY, salt TEXT NOT NULL, password_hash TEXT NOT NULL, created INTEGER NOT NULL)")
    return con

def password_hash(password, salt):
    return hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), 260000).hex()

def make_token(email):
    payload = f"{email}|{int(time.time()) + 60*60*24*14}"
    sig = hmac.new(SECRET.encode(), payload.encode(), hashlib.sha256).hexdigest()
    import base64
    return base64.urlsafe_b64encode((payload + "|" + sig).encode()).decode().rstrip("=")

def read_token(token):
    import base64
    try:
        raw = base64.urlsafe_b64decode(token + "=" * (-len(token) % 4)).decode()
        email, expiry, sig = raw.rsplit("|", 2)
        payload = f"{email}|{expiry}"
        expected = hmac.new(SECRET.encode(), payload.encode(), hashlib.sha256).hexdigest()
        if int(expiry) < time.time() or not hmac.compare_digest(sig, expected):
            return None
        return email
    except Exception:
        return None

def current_user(authorization):
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(401, "Sila log in dahulu.")
    email = read_token(authorization[7:])
    if not email:
        raise HTTPException(401, "Sesi tamat. Sila log in semula.")
    return email

class Credentials(BaseModel):
    email: EmailStr
    password: str

@app.get("/")
def home():
    return FileResponse(ROOT / "index.html")

@app.post("/api/auth/signup")
def signup(data: Credentials):
    if len(data.password) < 8:
        raise HTTPException(400, "Password mesti sekurang-kurangnya 8 aksara.")
    email = data.email.lower().strip()
    salt = secrets.token_hex(16)
    con = db()
    try:
        con.execute("INSERT INTO users VALUES (?,?,?,?)", (email, salt, password_hash(data.password, salt), int(time.time())))
        con.commit()
    except sqlite3.IntegrityError:
        raise HTTPException(409, "Email ini sudah berdaftar.")
    finally:
        con.close()
    return {"token": make_token(email), "email": email}

@app.post("/api/auth/guest")
def guest_login():
    # Guest sessions are temporary and do not create a registered user account.
    guest_id = secrets.token_hex(6)
    email = f"guest-{guest_id}@guest.zyrox"
    return {"token": make_token(email), "email": email, "guest": True}

@app.post("/api/auth/login")
def login(data: Credentials):
    email = data.email.lower().strip()
    con = db()
    row = con.execute("SELECT salt,password_hash FROM users WHERE email=?", (email,)).fetchone()
    con.close()
    if not row or not hmac.compare_digest(password_hash(data.password, row[0]), row[1]):
        raise HTTPException(401, "Email atau password tidak tepat.")
    return {"token": make_token(email), "email": email}

@app.get("/api/auth/me")
def me(authorization: str | None = Header(default=None)):
    return {"email": current_user(authorization)}

@app.get("/api/search")
def search(q: str, authorization: str | None = Header(default=None)):
    current_user(authorization)
    if not q.strip():
        return {"results": []}
    try:
        yt = YTMusic()
        found = yt.search(q.strip(), filter="songs", limit=20)
        results = []
        for item in found:
            video_id = item.get("videoId")
            if not video_id:
                continue
            artists = item.get("artists") or []
            results.append({
                "videoId": video_id,
                "title": item.get("title", "Untitled"),
                "artist": ", ".join(a.get("name", "") for a in artists if a.get("name")),
                "duration": item.get("duration"),
                "thumbnail": ((item.get("thumbnails") or [{}])[-1].get("url"))
            })
        return {"results": results}
    except Exception as exc:
        raise HTTPException(502, f"Carian YouTube Music gagal: {exc}")


@app.get("/api/lyrics")
def lyrics(track_name: str, artist_name: str = "", authorization: str | None = Header(default=None)):
    current_user(authorization)
    # LRCLIB is an independent lyrics service; availability varies by track.
    import urllib.parse, urllib.request, json
    params = urllib.parse.urlencode({"track_name": track_name, "artist_name": artist_name})
    req = urllib.request.Request(
        "https://lrclib.net/api/search?" + params,
        headers={"User-Agent": "ZYROX-MUSIC/1.0 (music player prototype)"}
    )
    try:
        with urllib.request.urlopen(req, timeout=12) as response:
            items = json.loads(response.read().decode("utf-8"))
        if not items:
            return {"syncedLyrics": None, "plainLyrics": None}
        best = next((x for x in items if x.get("syncedLyrics")), items[0])
        return {"syncedLyrics": best.get("syncedLyrics"), "plainLyrics": best.get("plainLyrics")}
    except Exception:
        return {"syncedLyrics": None, "plainLyrics": None}

@app.get("/api/stream/{video_id}")
def stream(video_id: str, authorization: str | None = Header(default=None)):
    current_user(authorization)
    if not re.fullmatch(r"[A-Za-z0-9_-]{6,20}", video_id):
        raise HTTPException(400, "Video ID tidak sah.")
    url = "https://www.youtube.com/watch?v=" + video_id
    options = {
        "format": "bestaudio[acodec!=none]/bestaudio",
        "noplaylist": True,
        "quiet": True,
        "no_warnings": True,
        "extractor_args": {"youtube": {"player_client": ["default"]}},
    }
    try:
        with yt_dlp.YoutubeDL(options) as ydl:
            info = ydl.extract_info(url, download=False)
            stream_url = info.get("url")
            if not stream_url:
                formats = info.get("requested_formats") or info.get("formats") or []
                audio_formats = [f for f in formats if f.get("acodec") not in (None, "none") and f.get("url")]
                if audio_formats:
                    stream_url = audio_formats[-1]["url"]
            if not stream_url:
                raise RuntimeError("Tiada audio stream tersedia.")
            return {"stream_url": stream_url, "title": info.get("title", "")}
    except Exception as exc:
        raise HTTPException(502, f"Gagal mendapatkan audio stream: {exc}")

# Serve optional static assets if added later.
