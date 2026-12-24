#!/bin/zsh
# Assemble a signed, standalone macOS app from the pinned SwiftPM product.
set -eu
setopt pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
community=0
if [[ "${1:-}" == --community ]]; then
    community=1
    shift
fi
target=${1:?Pass a new Tog.app output path}
[[ $# == 1 && ! -e "$target" && ! -L "$target" && "$target" == */Tog.app ]] || exit 1
target=${target:a}
here=${0:A:h}
work=$(mktemp -d)
trap '/usr/bin/python3 -c "import shutil, sys; shutil.rmtree(sys.argv[1])" "$work"' EXIT
app="$work/Tog.app"
build=${TOG_BUILD_NUMBER:-12}
[[ "$build" == <1-9999> && "$build" != 0* ]] || { echo "Invalid Tog build number" >&2; exit 1; }
"$here/swiftpm.zsh" build --product Tog
bin=$("$here/swiftpm.zsh" build --show-bin-path)
scratch=$("$here/swiftpm.zsh" scratch)
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Licenses" "$work/Tog.iconset"
cd "$app/Contents"
cp "$here/Info.plist" .
plutil -replace CFBundleVersion -string "$build" Info.plist
cp "$bin/Tog" MacOS/Tog
xcrun strip -S -x MacOS/Tog
xcrun xcstringstool compile "$here/Localizable.xcstrings" --output-directory Resources --serialization-format binary
for bundle in Alamofire_Alamofire CryptoSwift_CryptoSwift; do
    ditto "$bin/$bundle.bundle" "Resources/$bundle.bundle"
done
for dependency in Alamofire AXSwift CryptoSwift KeySender Magnet Sauce SelectedTextKit; do
    cp "$scratch/checkouts/$dependency/LICENSE" "Resources/Licenses/$dependency.txt"
done
cp "$here/Dog.png" Resources/Dog.png
cp "$here"/Attribution/google-*.png Resources/
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ "$scale" == 2 ]]; then suffix="@2x"; fi
        sips -z $((size*scale)) $((size*scale)) Resources/Dog.png --out "$work/Tog.iconset/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$work/Tog.iconset" -o Resources/Tog.icns
cp "$here/LICENSE" "$here/NOTICE" Resources/
if (( community )); then
    # Explicit public build, isolated from the stable identity used by install.py.
    codesign --force --sign - --timestamp=none "$app"
elif [[ -n "${TOG_SIGN_IDENTITY:-}" ]]; then
    [[ "$TOG_SIGN_IDENTITY" != "-" ]] || { echo "Ad hoc signing is disabled" >&2; exit 1; }
    if [[ "$TOG_SIGN_IDENTITY" == "Developer ID Application: "* ]]; then
        codesign --force --options runtime --timestamp --sign "$TOG_SIGN_IDENTITY" "$app"
    else
        codesign --force --deep --sign "$TOG_SIGN_IDENTITY" "$app"
    fi
else
    /usr/bin/python3 "$here/sign.py" "$app"
fi
codesign --verify --strict --deep "$app"
cd "$here"
mv "$app" "$target"
