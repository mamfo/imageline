#!/bin/bash
# Bumps the app version, builds the universal app, pushes the commit + tag and
# publishes a GitHub Release with the download asset. The GitHub Actions
# workflow for the tag re-runs the same build/checks and updates the same
# release idempotently when a hosted macOS runner is available.
#
# Usage:
#   ./scripts/release.sh 1.1.0
#
# Before running, update CHANGELOG.md and commit (the working tree must be clean).
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
VERSION="${1:-}"

if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Uso: ./scripts/release.sh <versão>    (ex.: ./scripts/release.sh 1.1.0)"
    exit 1
fi

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "Erro: esta pasta não é um repositório Git."
    exit 1
fi

if ! git remote get-url origin >/dev/null 2>&1; then
    echo "Erro: o remoto 'origin' não está configurado."
    exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
    echo "Erro: existem alterações por confirmar. Faça commit antes de publicar."
    git status --short
    exit 1
fi

TAG="v$VERSION"
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    echo "Erro: a tag $TAG já existe."
    exit 1
fi

PLIST="Resources/Info.plist"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
NEXT_BUILD=$((BUILD + 1))

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEXT_BUILD" "$PLIST"

git add "$PLIST"
git commit -m "Release $TAG"
git tag -a "$TAG" -m "Imageline $TAG"

CAN_PUBLISH=0
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    CAN_PUBLISH=1
fi

ASSET="$ROOT/dist/Imageline-${VERSION}-macOS-universal.zip"

if [ "$CAN_PUBLISH" = "1" ]; then
    echo "▸ A compilar a app universal para a release ${TAG}…"
    UNIVERSAL=1 "$ROOT/scripts/build_app.sh" >/dev/null
fi

echo "▸ A enviar main e a tag $TAG para o GitHub…"
git push origin main
git push origin "$TAG"

if [ "$CAN_PUBLISH" = "1" ]; then
    REPO_SLUG="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
    REPO_URL="$(gh repo view --json url --jq .url)"
    NOTES="$(mktemp -t imageline-release-notes)"
    cat > "$NOTES" <<EOF
## Imageline $TAG

App nativa para macOS que transforma uma fotografia num único traço contínuo e exporta SVG pronto a imprimir em 3D.

### Transferir
- **$(basename "$ASSET")** — binário universal (Apple Silicon + Intel). Descomprima e abra \`Imageline.app\`.

### Instalar
1. Descarregue e descomprima o ZIP.
2. Arraste \`Imageline.app\` para a pasta Aplicações.
3. Se o macOS avisar que a app não está notarizada, clique com o botão direito no ícone → **Abrir**.

Consulte o [CHANGELOG](https://github.com/${REPO_SLUG}/blob/main/CHANGELOG.md).
EOF

    echo "▸ A publicar a release $TAG no GitHub…"
    if gh release view "$TAG" >/dev/null 2>&1; then
        gh release upload "$TAG" "$ASSET" --clobber
        gh release edit "$TAG" --title "Imageline $TAG" --notes-file "$NOTES"
    elif ! gh release create "$TAG" "$ASSET" --title "Imageline $TAG" --notes-file "$NOTES"; then
        gh release upload "$TAG" "$ASSET" --clobber
        gh release edit "$TAG" --title "Imageline $TAG" --notes-file "$NOTES"
    fi
    rm -f "$NOTES"

    echo ""
    echo "Release publicada: $REPO_URL/releases/tag/$TAG"
    echo "Download direto:   $REPO_URL/releases/download/$TAG/$(basename "$ASSET")"
    echo "O workflow 'Release' do GitHub Actions recompila e atualiza a mesma release (idempotente)."
else
    echo ""
    echo "Tag $TAG enviada. O gh CLI não está autenticado, por isso a release será"
    echo "publicada pelo workflow 'Release' do GitHub Actions."
fi
