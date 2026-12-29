# Alterações

Todas as versões publicadas têm uma tag `vX.Y.Z` e uma release no GitHub com a app
universal (Apple Silicon + Intel) pronta a transferir.

## [1.0.0] — 2026-12-29

### Adicionado

- App nativa para macOS (AppKit + CoreGraphics) para transformar fotografias em
  desenhos de linhas.
- Importação por botão, menu (⌘O), arrastar e largar e associação de ficheiros.
- Pré-visualização em direto com alternância **Linhas / Original** (⌘1 / ⌘2).
- Ajustes de **Detalhe**, **Suavidade**, **Limpeza**, **Largura da peça** e
  **Espessura da linha**.
- Exportação **SVG para 3D** (contorno preenchido, pronto a extrudar) e
  **SVG em traço** (um único comando `M`).
- Pipeline de contornos com suavização, pontes mínimas por árvore geradora mínima
  e traço de Euler — sem linhas soltas.
- Verificação de atualizações integrada: **Imageline → Procurar atualizações…**.
- Workflow de GitHub Actions que compila a app universal, corre as verificações e
  publica a release com o ficheiro ZIP.
- Script `scripts/release.sh` para preparar e enviar uma nova versão.
- Interface e documentação em português.
