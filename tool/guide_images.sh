#!/bin/sh
# Passe les captures des guides de PNG en JPEG (sur un Mac).
cd "$(dirname "$0")/.." || exit 1
for f in docs/guide/fr/images/*.png docs/guide/en/images/*.png; do
  sips -s format jpeg -s formatOptions 80 --resampleWidth 1400 "$f" --out "${f%.png}.jpg" >/dev/null && rm "$f"
done
