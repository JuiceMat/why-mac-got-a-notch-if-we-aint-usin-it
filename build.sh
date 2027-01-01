#!/bin/zsh
# Compile l'app et crée build/Encoche.app.
# `./build.sh demo` crée à part « Encoche Démo.app », pour les essais : elle a ses propres réglages et autorisations.
# `./build.sh partage` crée build/partage/Encoche.zip, à donner : l'app sans certificat et l'installateur, qui la signe avec celui de chaque Mac.
# `./build.sh test` lance les tests.
# Un fichier « identifiant.local » (jamais publié) donne un autre identifiant à l'app de ce Mac. Le changer fait perdre réglages et autorisations.
set -e
cd "${0:A:h}"

if [[ $1 == test ]]; then
    mkdir -p .build/test
    clang -fobjc-arc -Wall -framework Foundation -o .build/test/medialink Tests/MediaLinkTests.m
    .build/test/medialink
    # Sans Xcode, Swift ne trouve pas tout seul ses outils de test.
    DEV=$(xcode-select -p)/Library/Developer
    FLAGS=()
    [[ -d $DEV/Frameworks/Testing.framework ]] && FLAGS=(-Xswiftc -F$DEV/Frameworks -Xlinker -rpath -Xlinker $DEV/Frameworks -Xlinker -rpath -Xlinker $DEV/usr/lib)
    exec swift test --scratch-path .build/test --disable-xctest $FLAGS
fi

APP=build/Encoche.app
OPTIONS=(-c release)
if [[ $1 == demo ]]; then
    APP="build/Encoche Démo.app"
    OPTIONS+=(--scratch-path .build/demo -Xswiftc -DDEMO)
fi

[[ $1 == partage ]] && APP=build/partage/Encoche.app

swift build $OPTIONS
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
ID=$(plutil -extract CFBundleIdentifier raw Info.plist)
[[ $1 != partage && -f identifiant.local ]] && ID=$(<identifiant.local)
[[ $1 == demo ]] && ID+=.demo
plutil -replace CFBundleIdentifier -string "$ID" "$APP/Contents/Info.plist"
cp "$(swift build $OPTIONS --show-bin-path)/Encoche" "$APP/Contents/MacOS/"
[[ $1 == demo ]] || strip -x "$APP/Contents/MacOS/Encoche"

LINK="$APP/Contents/Resources/MediaLink.dylib"
clang -dynamiclib -fobjc-arc -Os -Wall -framework Foundation -arch arm64 -arch arm64e -mmacosx-version-min=14.2 -o "$LINK" Helper/MediaLink.m
xattr -cr "$APP"
# Toujours le même certificat : macOS reconnaît l'app d'une version à l'autre et garde ses autorisations.
# Sans lui (sur un autre Mac), la signature est anonyme et il les redemande à chaque version.
IDENTITY=$(security find-identity -p codesigning | awk '/"Encoche"/ { print $2; exit }')
[[ $1 == partage ]] && IDENTITY=-
# « runtime » : macOS refuse qu'un autre programme glisse son code dans l'app pour profiter de ses autorisations.
codesign --force --sign "${IDENTITY:--}" --options runtime "$LINK"
codesign --force --sign "${IDENTITY:--}" --options runtime --entitlements Encoche.entitlements "$APP"
if [[ $1 == partage ]]; then
    # L'app reste compressée dans le dossier à donner : on ne peut pas l'ouvrir sans passer par l'installateur.
    DOSSIER=build/partage/Encoche
    rm -rf "$DOSSIER" "$DOSSIER.zip"
    mkdir "$DOSSIER"
    ditto -c -k --norsrc --noextattr --keepParent "$APP" "$DOSSIER/Encoche.zip"
    cp installer.sh "$DOSSIER/"
    ditto -c -k --norsrc --noextattr --keepParent "$DOSSIER" "$DOSSIER.zip"
    # Seul le fichier à donner reste : cette copie ne doit pas s'ouvrir à la place de l'app de ce Mac.
    rm -rf "$APP" "$DOSSIER"
    APP=build/partage/Encoche.zip
fi
echo "OK : $APP"
