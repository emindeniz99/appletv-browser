#!/bin/sh
# Makes fault_server.py's media: 40 s of a test pattern and a tone, as 2 s MPEG-TS segments,
# into the directory given (outside the repository; it is regenerated, not kept).
set -eu
out=${1:?usage: make_media.sh <directory>}
mkdir -p "$out"
ffmpeg -hide_banner -loglevel error -y \
  -f lavfi -i "testsrc=size=320x180:rate=25" -f lavfi -i "sine=frequency=440:sample_rate=44100" \
  -t 40 -c:v libx264 -profile:v baseline -g 50 -keyint_min 50 -sc_threshold 0 -pix_fmt yuv420p \
  -c:a aac -b:a 64k -f hls -hls_time 2 -hls_playlist_type vod \
  -hls_segment_filename "$out/seg%d.ts" "$out/index.m3u8"
ls "$out" | grep -c '\.ts$'
