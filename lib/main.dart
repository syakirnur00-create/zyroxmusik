import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.zyrox.music.channel.audio',
    androidNotificationChannelName: 'Zyrox Audio Playback',
    androidNotificationOngoing: true,
  );
  runApp(const ZyroxApp());
}

class SavedTrack {
  final String path;
  final String title;
  final String artist;

  SavedTrack({
    required this.path,
    required this.title,
    required this.artist,
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'title': title,
        'artist': artist,
      };

  factory SavedTrack.fromJson(Map<String, dynamic> json) => SavedTrack(
        path: json['path'] as String,
        title: json['title'] as String,
        artist: (json['artist'] as String?) ?? 'Lagu Tempatan',
      );
}

class LyricLine {
  final Duration time;
  final String text;
  LyricLine(this.time, this.text);
}

List<LyricLine> parseLrc(String content) {
  final lines = <LyricLine>[];
  final regex = RegExp(r'\[(\d{2}):(\d{2})\.(\d{2,3})\](.*)');
  for (final rawLine in content.split('\n')) {
    final match = regex.firstMatch(rawLine.trim());
    if (match == null) continue;
    final min = int.parse(match.group(1)!);
    final sec = int.parse(match.group(2)!);
    final msRaw = match.group(3)!;
    final ms = int.parse(msRaw.padRight(3, '0').substring(0, 3));
    final text = match.group(4)!.trim();
    lines.add(
      LyricLine(
        Duration(minutes: min, seconds: sec, milliseconds: ms),
        text.isEmpty ? '♪' : text,
      ),
    );
  }
  lines.sort((a, b) => a.time.compareTo(b.time));
  return lines;
}

class ZyroxApp extends StatelessWidget {
  const ZyroxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Zyrox',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: Colors.black,
        colorScheme: const ColorScheme.dark(primary: Colors.white),
        sliderTheme: const SliderThemeData(
          trackHeight: 3,
          thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: RoundSliderOverlayShape(overlayRadius: 16),
        ),
      ),
      home: const PlayerScreen(),
    );
  }
}

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const _prefsKey = 'zyrox_saved_playlist_v1';

  final _player = AudioPlayer();
  final _playlist = ConcatenatingAudioSource(children: []);
  final List<SavedTrack> _savedTracks = [];

  List<LyricLine> _lyrics = [];
  bool _showLyrics = true;

  @override
  void initState() {
    super.initState();
    _initPlayerAndPlaylist();
  }

  Future<void> _initPlayerAndPlaylist() async {
    await _player.setAudioSource(_playlist);
    await _loadSavedPlaylist();
  }

  AudioSource _buildAudioSource(SavedTrack track) {
    return AudioSource.uri(
      Uri.file(track.path),
      tag: MediaItem(
        id: track.path,
        title: track.title,
        artist: track.artist,
      ),
    );
  }

  Future<void> _savePlaylist() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = _savedTracks.map((t) => jsonEncode(t.toJson())).toList();
    await prefs.setStringList(_prefsKey, encoded);
  }

  Future<void> _loadSavedPlaylist() async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getStringList(_prefsKey) ?? [];
    final validTracks = <SavedTrack>[];

    for (final raw in rawList) {
      try {
        final track = SavedTrack.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        if (File(track.path).existsSync()) {
          validTracks.add(track);
        }
      } catch (_) {}
    }

    if (validTracks.isEmpty) return;

    _savedTracks
      ..clear()
      ..addAll(validTracks);

    await _playlist.clear();
    await _playlist.addAll(validTracks.map(_buildAudioSource).toList());
    if (mounted) setState(() {});
  }

  Future<void> _pickSongs() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      allowMultiple: true,
    );
    if (result == null) return;

    final addedSources = <AudioSource>[];
    for (final file in result.files) {
      final path = file.path;
      if (path == null) continue;
      if (_savedTracks.any((t) => t.path == path)) continue;

      final track = SavedTrack(
        path: path,
        title: file.name.replaceAll(RegExp(r'\.[^/.]+$'), ''),
        artist: 'Lagu Tempatan',
      );
      _savedTracks.add(track);
      addedSources.add(_buildAudioSource(track));
    }

    if (addedSources.isEmpty) return;

    await _playlist.addAll(addedSources);
    await _savePlaylist();

    if (!_player.playing && _playlist.length > 0) {
      await _player.play();
    }
  }

  Future<void> _removeTrackAt(int index) async {
    if (index < 0 || index >= _playlist.length) return;
    await _playlist.removeAt(index);
    if (index < _savedTracks.length) {
      _savedTracks.removeAt(index);
      await _savePlaylist();
    }
  }

  Future<void> _pickLrc() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['lrc', 'txt'],
    );
    final path = result?.files.single.path;
    if (path == null) return;

    final raw = await File(path).readAsString();
    setState(() {
      _lyrics = parseLrc(raw);
      _showLyrics = true;
    });
  }

  int _activeLyricIndex(Duration pos) {
    if (_lyrics.isEmpty) return -1;
    int idx = -1;
    for (int i = 0; i < _lyrics.length; i++) {
      if (pos >= _lyrics[i].time) {
        idx = i;
      } else {
        break;
      }
    }
    return idx;
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Latar belakang ambien + blur kaca
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -0.5),
                  radius: 1.2,
                  colors: [
                    Color(0xFF3A3A3A),
                    Color(0xFF121212),
                    Colors.black,
                  ],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Container(color: Colors.black.withValues(alpha: 0.35)),
            ),
          ),

          // Kandungan utama
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'ZYROX MUSIC',
                        style: TextStyle(
                          letterSpacing: 2,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            icon: Icon(_showLyrics ? Icons.lyrics : Icons.queue_music),
                            tooltip: _showLyrics ? 'Tukar ke Playlist' : 'Tukar ke Lirik',
                            onPressed: () => setState(() => _showLyrics = !_showLyrics),
                          ),
                          IconButton(
                            icon: const Icon(Icons.subtitles_outlined),
                            tooltip: 'Muat Fail .LRC',
                            onPressed: _pickLrc,
                          ),
                          IconButton(
                            icon: const Icon(Icons.library_add),
                            tooltip: 'Tambah Lagu',
                            onPressed: _pickSongs,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Kad kaca maklumat lagu, lirik & playlist tersimpan
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                          ),
                          child: Column(
                            children: [
                              StreamBuilder<SequenceState?>(
                                stream: _player.sequenceStateStream,
                                builder: (context, snapshot) {
                                  final tag = snapshot.data?.currentSource?.tag as MediaItem?;
                                  return Row(
                                    children: [
                                      Container(
                                        width: 64,
                                        height: 64,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(18),
                                          gradient: const LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: [Color(0xFF4A4A4A), Color(0xFF141414)],
                                          ),
                                          border: Border.all(color: Colors.white24),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Colors.black54,
                                              blurRadius: 16,
                                              offset: Offset(0, 8),
                                            ),
                                          ],
                                        ),
                                        child: const Icon(Icons.music_note_rounded, size: 30),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              tag?.title ?? 'Tiada lagu dipilih',
                                              style: const TextStyle(
                                                fontSize: 19,
                                                fontWeight: FontWeight.bold,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              tag?.artist ?? 'Tekan + untuk tambah lagu ke playlist',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(color: Colors.white60),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 16),

                              if (_showLyrics)
                                Expanded(
                                  child: _lyrics.isEmpty
                                      ? Center(
                                          child: Text(
                                            'Tiada fail .lrc dimuatkan.\nTekan ikon sari kata di atas untuk pilih fail .lrc',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(color: Colors.white.withValues(alpha: 0.6)),
                                          ),
                                        )
                                      : StreamBuilder<Duration>(
                                          stream: _player.positionStream,
                                          builder: (context, snapshot) {
                                            final activeIdx = _activeLyricIndex(
                                              snapshot.data ?? Duration.zero,
                                            );
                                            return ListView.builder(
                                              itemCount: _lyrics.length,
                                              itemBuilder: (context, index) {
                                                final isCurrent = index == activeIdx;
                                                return Padding(
                                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                                  child: AnimatedDefaultTextStyle(
                                                    duration: const Duration(milliseconds: 250),
                                                    textAlign: TextAlign.center,
                                                    style: DefaultTextStyle.of(context).style.copyWith(
                                                      fontSize: isCurrent ? 18 : 15,
                                                      fontWeight: isCurrent
                                                          ? FontWeight.w700
                                                          : FontWeight.normal,
                                                      color: isCurrent
                                                          ? Colors.white
                                                          : Colors.white.withValues(alpha: 0.45),
                                                    ),
                                                    child: Text(_lyrics[index].text),
                                                  ),
                                                );
                                              },
                                            );
                                          },
                                        ),
                                )
                              else
                                Expanded(
                                  child: StreamBuilder<SequenceState?>(
                                    stream: _player.sequenceStateStream,
                                    builder: (context, snapshot) {
                                      final seq = snapshot.data?.sequence ?? [];
                                      final curIdx = snapshot.data?.currentIndex;
                                      if (seq.isEmpty) {
                                        return Center(
                                          child: Text(
                                            'Playlist masih kosong',
                                            style: TextStyle(color: Colors.white.withValues(alpha: 0.6)),
                                          ),
                                        );
                                      }
                                      return ListView.builder(
                                        itemCount: seq.length,
                                        itemBuilder: (context, idx) {
                                          final item = seq[idx].tag as MediaItem;
                                          final playingNow = idx == curIdx;
                                          return Material(
                                            type: MaterialType.transparency,
                                            child: ListTile(
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(16),
                                            ),
                                            tileColor: playingNow ? Colors.white10 : null,
                                            leading: Icon(
                                              playingNow ? Icons.graphic_eq : Icons.music_note,
                                              color: playingNow
                                                  ? Colors.white
                                                  : Colors.white54,
                                            ),
                                            title: Text(
                                              item.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontWeight: playingNow
                                                    ? FontWeight.bold
                                                    : FontWeight.normal,
                                              ),
                                            ),
                                            trailing: IconButton(
                                              icon: const Icon(Icons.delete_outline, size: 20),
                                              onPressed: () => _removeTrackAt(idx),
                                            ),
                                            onTap: () => _player.seek(Duration.zero, index: idx),
                                          ));
                                        },
                                      );
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // Seek bar & masa lagu
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: StreamBuilder<Duration?>(
                    stream: _player.durationStream,
                    builder: (context, durationSnap) {
                      final total = durationSnap.data ?? Duration.zero;
                      return StreamBuilder<Duration>(
                        stream: _player.positionStream,
                        builder: (context, positionSnap) {
                          var position = positionSnap.data ?? Duration.zero;
                          if (position > total) position = total;
                          final maxMs = total.inMilliseconds.toDouble();
                          return Column(
                            children: [
                              Slider(
                                min: 0,
                                max: maxMs > 0 ? maxMs : 1,
                                value: maxMs > 0 ? position.inMilliseconds.toDouble() : 0,
                                activeColor: Colors.white,
                                inactiveColor: Colors.white24,
                                onChanged: maxMs > 0
                                    ? (val) => _player.seek(Duration(milliseconds: val.toInt()))
                                    : null,
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      _formatDuration(position),
                                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                                    ),
                                    Text(
                                      _formatDuration(total),
                                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),

                // Kawalan utama (Shuffle, Prev, Play/Pause, Next, Repeat)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(44),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                    ),
                    child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      StreamBuilder<bool>(
                        stream: _player.shuffleModeEnabledStream,
                        builder: (context, snapshot) {
                          final enabled = snapshot.data ?? false;
                          return IconButton(
                            icon: Icon(
                              Icons.shuffle,
                              color: enabled ? Colors.white : Colors.white54,
                            ),
                            tooltip: 'Shuffle',
                            onPressed: () async {
                              final target = !enabled;
                              if (target) {
                                await _player.shuffle();
                              }
                              await _player.setShuffleModeEnabled(target);
                            },
                          );
                        },
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(Icons.skip_previous_rounded, size: 36),
                        onPressed: _player.hasPrevious ? _player.seekToPrevious : null,
                      ),
                      const SizedBox(width: 8),
                      StreamBuilder<PlayerState>(
                        stream: _player.playerStateStream,
                        builder: (context, snapshot) {
                          final playing = snapshot.data?.playing ?? false;
                          return IconButton.filled(
                            iconSize: 40,
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black,
                              fixedSize: const Size(72, 72),
                            ),
                            icon: Icon(
                              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            ),
                            onPressed: playing ? _player.pause : _player.play,
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.skip_next_rounded, size: 36),
                        onPressed: _player.hasNext ? _player.seekToNext : null,
                      ),
                      const SizedBox(width: 4),
                      StreamBuilder<LoopMode>(
                        stream: _player.loopModeStream,
                        builder: (context, snapshot) {
                          final mode = snapshot.data ?? LoopMode.off;
                          final icon = mode == LoopMode.one ? Icons.repeat_one : Icons.repeat;
                          final color = mode == LoopMode.off
                              ? Colors.white54
                              : Colors.white;
                          return IconButton(
                            icon: Icon(icon, color: color),
                            tooltip: 'Repeat',
                            onPressed: () {
                              final nextMode = switch (mode) {
                                LoopMode.off => LoopMode.all,
                                LoopMode.all => LoopMode.one,
                                LoopMode.one => LoopMode.off,
                              };
                              _player.setLoopMode(nextMode);
                            },
                          );
                        },
                      ),
                    ],
                  ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
