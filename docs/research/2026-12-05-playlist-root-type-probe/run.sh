#!/bin/sh
# Runs the matrix in docs/research/2026-12-05-playlist-root-type.md on macOS.
# Usage: run.sh <test.mp4> <work dir>   (test.mp4: build/test-pages/test.mp4 from the test server)
set -eu
here=$(cd "$(dirname "$0")" && pwd)
video=$1
work=$2
mkdir -p "$work/assets"
ffmpeg -loglevel error -y -i "$video" -map 0:v -c copy -f hls -hls_time 4 -hls_playlist_type vod \
    -hls_segment_filename "$work/assets/video_%d.ts" "$work/assets/video.m3u8"
ffmpeg -loglevel error -y -i "$video" -map 0:a -c copy -f hls -hls_time 4 -hls_playlist_type vod \
    -hls_segment_filename "$work/assets/aud_%d.ts" "$work/assets/audio.m3u8"
cp "$here/main.swift" "$here/../../../Packages/BrowserCore/Sources/BrowserCore/PlaylistRewrite.swift" "$work/"
swiftc -O -o "$work/probe" "$work/main.swift" "$work/PlaylistRewrite.swift"
port=8475
python3 "$here/server.py" "$work/assets" "$port" 2>"$work/server.log" &
server=$!
trap 'kill "$server"' EXIT
sleep 1
base="http://127.0.0.1:$port/hls/film.mp4"
# The root's name and the names of the playlists it lists, each way.
for root in "txt/master.txt?s=tok&o=255" "m3u8/master.m3u8?s=tok&o=255" "m3u8/master.txt?s=tok" \
    "txt/master.m3u8?s=tok" "m3u8/master" "none/master.m3u8" "php/master.m3u8" "mp4/master.m3u8" \
    "m3u8/noaudio/master.txt" "txt/noaudio/master.m3u8"; do
    "$work/probe" "$base/$root" loader </dev/null | grep RESULT
done
"$work/probe" "$base/txt/master.txt?s=tok&o=255" direct </dev/null | grep RESULT
# What the loader can change for a root named .txt, then the same names with the override.
for knob in NORANGES=1 ROOTTYPE=com.apple.m3u8-playlist ROOTTYPE=application/vnd.apple.mpegurl REDIRECTROOT=1; do
    env "$knob" "$work/probe" "$base/txt/master.txt?s=tok&o=255" loader </dev/null | grep RESULT | sed "s|^|$knob |"
done
for root in "txt/master.txt?s=tok&o=255" "none/master" "php/master.php?x=y" "mp4/master.mp4"; do
    OVERRIDE=application/vnd.apple.mpegurl "$work/probe" "$base/$root" loader </dev/null | grep RESULT |
        sed "s|^|OVERRIDE |"
done
