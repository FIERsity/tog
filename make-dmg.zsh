#!/bin/zsh
# Stage only the signed application. This never submits or publishes the image.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
if [[ $# != 3 || ( "$1" != --preview && "$1" != --community && "$1" != --distribution ) ]]; then
    echo 'Usage: ./make-dmg.zsh --preview|--community|--distribution /path/Tog.app /new/path.dmg' >&2
    exit 2
fi
mode=$1
app=${2:a}
out=${3:a}
[[ -d "$app" && "$app" == */Tog.app && "$out" == *.dmg && ! -e "$out" && ! -L "$out" ]] || {
    echo 'Pass a Tog.app and a new .dmg output path' >&2
    exit 2
}
[[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == com.fiersity.Tog ]]
codesign --verify --strict --deep "$app"
volume="Tog Preview"
if [[ "$mode" == --community ]]; then
    details=$(codesign -dv --verbose=4 "$app" 2>&1)
    if ! grep -Fxq 'Signature=adhoc' <<< "$details"; then
        echo 'Use package.zsh --community to avoid embedding a personal signing identity.' >&2
        exit 1
    fi
    volume="Tog Community"
elif [[ "$mode" == --distribution ]]; then
    identity=${TOG_SIGN_IDENTITY:-}
    details=$(codesign -dv --verbose=4 "$app" 2>&1)
    if [[ "$identity" != "Developer ID Application: "* ]] ||
        ! grep -Fxq "Authority=$identity" <<< "$details" ||
        ! grep -Eq 'flags=.*runtime' <<< "$details" ||
        ! grep -q '^Timestamp=' <<< "$details"; then
        echo 'Rebuild with a matching Developer ID Application identity, hardened runtime and timestamp.' >&2
        exit 1
    fi
    volume=Tog
fi
work=$(mktemp -d)
trap '/usr/bin/python3 -c "import shutil, sys; shutil.rmtree(sys.argv[1])" "$work"' EXIT
mkdir "$work/root"
ditto --noextattr --noqtn --noacl "$app" "$work/root/Tog.app"
codesign --verify --strict --deep "$work/root/Tog.app"
ln -s /Applications "$work/root/Applications"
hdiutil create -quiet -format UDZO -fs HFS+ -volname "$volume" -srcfolder "$work/root" "$work/Tog.dmg"
if [[ "$mode" == --distribution ]]; then
    codesign --timestamp --sign "$identity" -i com.fiersity.Tog.diskimage "$work/Tog.dmg"
    codesign --verify --strict "$work/Tog.dmg"
    echo 'Signed for submission. Notarize and staple before distributing.'
elif [[ "$mode" == --community ]]; then
    echo 'Community build. Ad hoc signature, no Developer ID or Apple notarization.'
else
    echo 'Local preview only. Do not publish this disk image.'
fi
hdiutil verify -quiet "$work/Tog.dmg"
mv -n "$work/Tog.dmg" "$out"
[[ ! -e "$work/Tog.dmg" ]]
echo "$out"
