#!/usr/bin/env zsh
set -euo pipefail

# Skrip Otomatis Publikasi Rilis GitHub OTA (MAG2603/Us)
# Penggunaan: GITHUB_TOKEN=ghp_xxx ./scripts/publish_github_release.sh [versi, misal: v1.0.7+8]

OWNER="MAG2603"
REPO="Us"
VERSION_TAG="${1:-v1.0.7+8}"
APK_PATH="Us-App-Release.apk"

if [[ ! -f "$APK_PATH" ]]; then
  echo "Error: File $APK_PATH tidak ditemukan di direktori utama."
  exit 1
fi

TOKEN="${GITHUB_TOKEN:-$(printf "protocol=https\nhost=github.com\n\n" | git credential-osxkeychain get 2>/dev/null | grep '^password=' | cut -d= -f2 || true)}"

if [[ -z "$TOKEN" ]]; then
  echo "Error: Token GitHub tidak ditemukan. Jalankan dengan: GITHUB_TOKEN=ghp_xxx ./scripts/publish_github_release.sh $VERSION_TAG"
  exit 1
fi

echo "1. Memastikan repositori GitHub $OWNER/$REPO tersedia..."
REPO_STATUS=$(curl -s -o /dev/null -w "%{http_code}" -H "Authorization: token $TOKEN" "https://api.github.com/repos/$OWNER/$REPO")
if [[ "$REPO_STATUS" == "404" ]]; then
  echo "   Membuat repositori publik $OWNER/$REPO untuk saluran OTA..."
  curl -s -X POST -H "Authorization: token $TOKEN" -H "Accept: application/vnd.github+json" \
    https://api.github.com/user/repos \
    -d "{\"name\":\"$REPO\",\"description\":\"Us Couple Companion App & OTA Release Channel\",\"private\":false}" > /dev/null
fi

echo "2. Melakukan push kode ke GitHub ($OWNER/$REPO)..."
git remote remove origin 2>/dev/null || true
git remote add origin "https://$OWNER:$TOKEN@github.com/$OWNER/$REPO.git"
git branch -M main
git push -u origin main --force

echo "3. Membuat GitHub Release $VERSION_TAG..."
RELEASE_JSON=$(curl -s -X POST \
  -H "Authorization: token $TOKEN" \
  -H "Accept: application/vnd.github+json" \
  "https://api.github.com/repos/$OWNER/$REPO/releases" \
  -d "{\"tag_name\":\"$VERSION_TAG\",\"name\":\"Us App $VERSION_TAG\",\"body\":\"Pembaruan resmi OTA aplikasi Us ($VERSION_TAG).\",\"draft\":false,\"prerelease\":false}")

UPLOAD_URL=$(echo "$RELEASE_JSON" | python3 -c "import sys, json; data=json.load(sys.stdin); print(data.get('upload_url','').split('{')[0])")

if [[ -z "$UPLOAD_URL" ]]; then
  echo "   Rilis $VERSION_TAG sudah ada, memperbarui asset APK..."
  RELEASE_JSON=$(curl -s -H "Authorization: token $TOKEN" "https://api.github.com/repos/$OWNER/$REPO/releases/tags/$VERSION_TAG")
  UPLOAD_URL=$(echo "$RELEASE_JSON" | python3 -c "import sys, json; data=json.load(sys.stdin); print(data.get('upload_url','').split('{')[0])")
  OLD_ASSET_ID=$(echo "$RELEASE_JSON" | python3 -c "import sys, json; assets=json.load(sys.stdin).get('assets',[]); print(next((a['id'] for a in assets if a.get('name')=='Us-App-Release.apk'), ''))")
  if [[ -n "$OLD_ASSET_ID" ]]; then
    curl -s -X DELETE -H "Authorization: token $TOKEN" "https://api.github.com/repos/$OWNER/$REPO/releases/assets/$OLD_ASSET_ID" > /dev/null
  fi
fi

echo "4. Mengunggah $APK_PATH ke GitHub Releases..."
curl -s -X POST \
  -H "Authorization: token $TOKEN" \
  -H "Content-Type: application/vnd.android.package-archive" \
  --data-binary @"$APK_PATH" \
  "${UPLOAD_URL}?name=Us-App-Release.apk" > /dev/null

# Kembalikan URL remote bersih tanpa token
git remote set-url origin "https://github.com/$OWNER/$REPO.git"

echo "✓ Selesai! Rilis OTA $VERSION_TAG telah aktif di: https://github.com/$OWNER/$REPO/releases/latest/download/Us-App-Release.apk"
