#!/usr/bin/env bash
# Memutar daftar video malam ini ke siaran langsung.
# Bagian-bagian video diunduh dari rilis repo ini, digabung bila lebih
# dari satu, lalu diputar berulang sampai batas durasi tercapai.
set -euo pipefail

JENIS="${JENIS:?jenis siaran belum diisi}"
BASIS_URL="${BASIS_URL:?alamat dasar rilis belum diisi}"
KUNCI_STREAM="${KUNCI_STREAM:-}"
DURASI_MENIT="${DURASI_MENIT:-330}"
UJI="${UJI:-0}"

DAFTAR="daftar/${JENIS}.txt"
[ -f "$DAFTAR" ] || { echo "daftar tidak ditemukan: $DAFTAR" >&2; exit 1; }

mkdir -p bahan
: > bahan/gabung.txt
jumlah=0
while IFS= read -r nama; do
  [ -n "$nama" ] || continue
  jumlah=$((jumlah + 1))
  echo "unduh $nama"
  curl -L --fail --retry 3 --connect-timeout 30 --max-time 1800 \
    -o "bahan/$nama" "$BASIS_URL/$nama"
  [ -s "bahan/$nama" ] || { echo "unduhan kosong: $nama" >&2; exit 1; }
  printf "file '%s'\n" "$nama" >> bahan/gabung.txt
done < "$DAFTAR"

if [ "$jumlah" -gt 1 ]; then
  (cd bahan && ffmpeg -hide_banner -v error -f concat -safe 0 \
    -i gabung.txt -c copy putaran.mp4 -y)
  VIDEO="bahan/putaran.mp4"
else
  VIDEO="bahan/$(head -n 1 "$DAFTAR")"
fi

durasi="$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$VIDEO")"
echo "video siap: $VIDEO, durasi ${durasi} detik, $jumlah bagian"

SARING="scale=1280:720:force_original_aspect_ratio=decrease,pad=1280:720:(ow-iw)/2:(oh-ih)/2,format=yuv420p"

if [ "$UJI" = "1" ]; then
  TUJUAN="hasil-uji.flv"
  BATAS=20
  echo "mode uji: menulis $TUJUAN selama ${BATAS} detik"
else
  [ -n "$KUNCI_STREAM" ] || { echo "kunci stream kosong" >&2; exit 1; }
  TUJUAN="rtmps://a.rtmps.youtube.com:443/live2/${KUNCI_STREAM}"
  BATAS=$((DURASI_MENIT * 60))
  echo "mulai siaran, batas ${DURASI_MENIT} menit"
fi

set +e
timeout "$BATAS" ffmpeg -hide_banner -loglevel warning \
  -re -stream_loop -1 -i "$VIDEO" \
  -vf "$SARING" \
  -c:v libx264 -preset veryfast -b:v 2500k -maxrate 2500k -bufsize 5000k \
  -pix_fmt yuv420p -g 60 -r 30 \
  -c:a aac -b:a 128k -ar 44100 \
  -f flv "$TUJUAN"
kode=$?
set -e

echo "ffmpeg berhenti, kode $kode"
# 124 = dihentikan batas durasi, itu akhir yang normal.
if [ "$kode" -ne 0 ] && [ "$kode" -ne 124 ]; then
  exit "$kode"
fi
