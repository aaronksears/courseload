#!/usr/bin/env bash
# Builds a signed CourseLoad.apk for Android phones.
#
#   bash android/build-apk.sh            -> android/build/CourseLoad.apk
#   bash android/build-apk.sh --publish  -> also uploads it to your CourseLoad server,
#                                           which offers it on the website's Settings
#                                           page and as an update inside the app.
#
# Needs a JDK (17 or newer) and the Android SDK; docs/android.md says how to get them.
# --publish asks for your server's address and your CourseLoad sign-in (only the
# server's owner can publish). Set COURSELOAD_SERVER to skip the first question,
# and NOTES="what changed" to show a line with the update.
#
# The first run makes a signing key in ../android-signing, next to this repository
# (set COURSELOAD_ANDROID_SIGNING to keep it elsewhere). BACK THAT FOLDER UP. Android
# only installs an update signed with the same key, so without it everyone would have
# to uninstall the app first, losing any recording that hasn't uploaded.
set -euo pipefail
PUBLISH=0
[[ "${1:-}" == "--publish" ]] && PUBLISH=1
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$HERE")"

if [[ -z "${JAVA_HOME:-}" ]]; then
  for d in /opt/homebrew/opt/openjdk@21 /usr/local/opt/openjdk@21; do [[ -d "$d" ]] && export JAVA_HOME="$d" && break; done
fi
if [[ -z "${ANDROID_HOME:-}" ]]; then
  for d in /opt/homebrew/share/android-commandlinetools "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do [[ -d "$d" ]] && export ANDROID_HOME="$d" && break; done
fi
[[ -n "${ANDROID_HOME:-}" ]] || { echo "The Android SDK isn't installed. See docs/android.md."; exit 1; }

export COURSELOAD_ANDROID_SIGNING="${COURSELOAD_ANDROID_SIGNING:-$(dirname "$REPO")/android-signing}"
KEYS="$COURSELOAD_ANDROID_SIGNING"
if [[ ! -f "$KEYS/courseload.jks" || ! -f "$KEYS/signing.properties" ]]; then
  if [[ -e "$KEYS/courseload.jks" || -e "$KEYS/signing.properties" ]]; then
    echo "Half of the signing key is missing from $KEYS. Restore both files from your backup."; exit 1
  fi
  echo "Making a signing key in $KEYS"
  mkdir -p "$KEYS" && chmod 700 "$KEYS"
  (umask 077
   PASSWORD="$(openssl rand -hex 24)"
   export PASSWORD
   "${JAVA_HOME:+$JAVA_HOME/bin/}keytool" -genkeypair -keystore "$KEYS/courseload.jks" -alias courseload -keyalg RSA -keysize 4096 \
     -validity 18250 -storepass:env PASSWORD -keypass:env PASSWORD -dname "CN=CourseLoad" 2>/dev/null
   echo "password=$PASSWORD" > "$KEYS/signing.properties")
  echo "BACK UP THAT FOLDER. Without it you can't update the app on anyone's phone."
fi

# The build number is how many commits have changed the app, so it only goes up.
COURSELOAD_BUILD="${COURSELOAD_BUILD:-$(git -C "$REPO" rev-list --count HEAD -- android kotlin 2>/dev/null || echo 1)}"
[[ "$COURSELOAD_BUILD" -ge 1 ]] || COURSELOAD_BUILD=1
export COURSELOAD_BUILD
if [[ -n "$(git -C "$REPO" status --porcelain -- android kotlin 2>/dev/null)" ]]; then
  echo "Note: android/ or kotlin/ has changes that aren't committed, so this build shares its number with the last commit."
fi

echo "Building CourseLoad for Android (build $COURSELOAD_BUILD)…"
(cd "$HERE" && ./gradlew --console=plain -q :core:test :look:desktopTest :pages:desktopTest :app:testDebugUnitTest :app:assembleRelease)
mkdir -p "$HERE/build"
APK="$HERE/build/CourseLoad.apk"
cp "$HERE/app/build/outputs/apk/release/app-release.apk" "$APK"
echo "Built $APK"

if [[ $PUBLISH == 0 ]]; then
  echo "Copy it to the phone and open it there, or run this again with --publish to put it on your server."
  exit 0
fi

SERVER="${COURSELOAD_SERVER:-}"
[[ -n "$SERVER" ]] || read -r -p "Your CourseLoad server (like https://courseload.example.com): " SERVER
SERVER="${SERVER%/}"
read -r -p "CourseLoad username: " USERNAME
read -r -s -p "Password: " PASSWORD; echo
TOKEN="$(USERNAME="$USERNAME" PASSWORD="$PASSWORD" python3 -c '
import json, os, sys, urllib.request
req = urllib.request.Request(sys.argv[1] + "/api/auth/token", method="POST",
    data=json.dumps({"username": os.environ["USERNAME"], "password": os.environ["PASSWORD"]}).encode(),
    headers={"Content-Type": "application/json", "User-Agent": "CourseLoad-build"})
try:
    print(json.load(urllib.request.urlopen(req))["token"])
except Exception as e:
    sys.exit(f"Sign-in failed: {e}")
' "$SERVER")"
unset PASSWORD
echo "Uploading build $COURSELOAD_BUILD to ${SERVER}…"
RESULT="$(curl -sS -w '\n%{http_code}' -H "Authorization: Bearer $TOKEN" \
  -F "apk=@$APK;type=application/octet-stream" \
  --form-string "build=$COURSELOAD_BUILD" --form-string "notes=${NOTES:-}" "$SERVER/api/android/build")"
case "${RESULT##*$'\n'}" in
  200) echo "Published. Phones with the app offer build $COURSELOAD_BUILD the next time it's opened."
       echo "New phones: open $SERVER in Chrome, then Settings > Install on your phone." ;;
  404|405) echo "Your server doesn't know about the Android app yet. Press Update now in Settings > Server, then run this again."; exit 1 ;;
  *) echo "The server refused it: ${RESULT%$'\n'*}"; exit 1 ;;
esac
