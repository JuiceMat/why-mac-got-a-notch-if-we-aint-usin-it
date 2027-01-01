#!/bin/zsh
# Installe Encoche, ou la met à jour, en la signant avec un certificat propre à ce Mac.
# Le certificat est créé ici à la première installation. Sa clé reste dans le trousseau : elle n'est ni affichée, ni envoyée, ni exportable.
# Grâce à lui, macOS reconnaît l'app d'une version à l'autre et garde les autorisations accordées.
# Lancé seul depuis Internet, il télécharge l'app ; lancé depuis le dossier Encoche, il prend celle qui est à côté.
# Tout est dans une fonction : si le téléchargement du script s'interrompt, rien ne s'exécute à moitié.
installer() {
set -e
umask 077
PATH=/usr/bin:/bin:/usr/sbin:/sbin
ORIGINE=https://github.com/JuiceMat/why-mac-got-a-notch-if-we-aint-usin-it/releases/latest/download/Encoche.zip
stop() { print -u2 "\n✗ $1"; exit 1 }

[[ $(uname -m) == arm64 ]] || stop "Encoche demande un Mac avec une puce Apple (M1 ou plus récent)."
autoload -Uz is-at-least
is-at-least 14.2 "$(sw_vers -productVersion)" || stop "Encoche demande macOS 14.2 ou plus récent."

DOSSIER=/Applications
[[ -w $DOSSIER ]] || { DOSSIER="$HOME/Applications"; mkdir -p "$DOSSIER" }
APP="$DOSSIER/Encoche.app"
TEMP=$(mktemp -d)
trap 'rm -rf "$TEMP"' EXIT

if [[ ${SCRIPT:t} == installer.sh ]]; then
    ARCHIVE="${SCRIPT:A:h}/Encoche.zip"
    [[ -f $ARCHIVE ]] || stop "Encoche.zip manque : garde tous les fichiers du dossier téléchargé ensemble."
    print "1/3  Vérification de l'app"
else
    print "1/3  Téléchargement et vérification de l'app"
    curl -fsSL --proto '=https' --proto-redir '=https' -o "$TEMP/dossier.zip" "$ORIGINE" || stop "Le téléchargement a échoué. Vérifie ta connexion, puis réessaie."
    ditto -x -k "$TEMP/dossier.zip" "$TEMP"
    ARCHIVE="$TEMP/Encoche/Encoche.zip"
fi
ditto -x -k "$ARCHIVE" "$TEMP/app"
NOUVELLE="$TEMP/app/Encoche.app"
codesign --verify --strict --deep "$NOUVELLE" 2>/dev/null || stop "Le fichier est abîmé ou a été modifié. Télécharge-le de nouveau."
xattr -dr com.apple.quarantine "$NOUVELLE" 2>/dev/null || true

identite() { security find-identity -p codesigning | awk '/"Encoche"/ { print $2; exit }' }
if [[ -z $(identite) ]]; then
    print "2/3  Création de ton certificat, sur ce Mac"
    cat > "$TEMP/reglages" <<'FIN'
[req]
distinguished_name = nom
x509_extensions = usage
prompt = no
[nom]
CN = Encoche
[usage]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
FIN
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TEMP/reglages" -keyout "$TEMP/cle" -out "$TEMP/certificat" 2>/dev/null
    export PASSE=$(openssl rand -hex 16)
    openssl pkcs12 -export -name Encoche -inkey "$TEMP/cle" -in "$TEMP/certificat" -out "$TEMP/identite.p12" -passout env:PASSE
    TROUSSEAU=$(security default-keychain -d user | sed -E 's/^ *"(.*)"$/\1/')
    # -x : la clé ne pourra plus sortir du trousseau. Seul l'outil de signature de macOS peut s'en servir sans demander.
    security import "$TEMP/identite.p12" -k "$TROUSSEAU" -P "$PASSE" -x -T /usr/bin/codesign >/dev/null || stop "macOS a refusé d'enregistrer le certificat."
    unset PASSE
    rm -f "$TEMP/cle" "$TEMP/identite.p12"
else
    print "2/3  Ton certificat existe déjà, je le garde"
fi
IDENTITE=$(identite)
[[ -n $IDENTITE ]] || stop "Le certificat est introuvable dans le trousseau."

print "3/3  Signature et installation"
print "     Si une fenêtre de macOS parle de la clé « Encoche », entre le mot de passe de ta session, puis clique sur « Toujours autoriser »."
codesign --force --sign "$IDENTITE" --options runtime "$NOUVELLE/Contents/Resources/MediaLink.dylib" 2>/dev/null &&
    codesign --force --sign "$IDENTITE" --options runtime --preserve-metadata=entitlements "$NOUVELLE" 2>/dev/null &&
    codesign --verify --strict --deep "$NOUVELLE" || stop "La signature a échoué. L'app déjà installée n'a pas été touchée."
chmod -R go+rX "$NOUVELLE"

pkill -f "^$APP/Contents/MacOS/Encoche" && sleep 1 || true
# L'ancienne app est gardée jusqu'à ce que la nouvelle soit en place.
ANCIENNE="$TEMP/ancienne.app"
[[ ! -e $APP ]] || mv "$APP" "$ANCIENNE"
mv "$NOUVELLE" "$APP" || {
    rm -rf "$APP"
    [[ ! -e $ANCIENNE ]] || mv "$ANCIENNE" "$APP"
    stop "L'installation a échoué. L'ancienne version, s'il y en avait une, a été remise en place."
}
open "$APP"
print "\n✓ Encoche est installée. À la première ouverture, macOS demande quelques autorisations : accepte celles que tu veux."
}
SCRIPT="$0"
installer
