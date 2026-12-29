# Imageline

**Uma fotografia. Uma só linha. Zero linhas soltas.**

[![Release](https://github.com/mamfo/imageline/actions/workflows/release.yml/badge.svg)](https://github.com/mamfo/imageline/actions/workflows/release.yml)
[![Última versão](https://img.shields.io/github/v/release/mamfo/imageline?label=vers%C3%A3o)](https://github.com/mamfo/imageline/releases/latest)
[![Transferências](https://img.shields.io/github/downloads/mamfo/imageline/total)](https://github.com/mamfo/imageline/releases)

App nativa para macOS que transforma uma fotografia num desenho de linhas — um único
traço contínuo — e exporta o resultado em SVG. O objetivo é a impressão 3D: todas as
linhas ficam ligadas entre si, pelo que o resultado é uma peça única, pronta a extrudar.

**Foco em pessoas e animais (v1.1.0):** o fundo da fotografia é ignorado. A app deteta
pessoas e animais com o framework Vision da Apple e desenha apenas esses sujeitos.

**Traço limpo (v1.2.0):** as ligações entre contornos são curvas tangentes ao traço,
nunca segmentos retos, e os micro-ramos são podados. O resultado deixa de ter "paus"
e linhas estranhas.

![Ecrã inicial do Imageline](docs/screenshot-inicio.png)

![Cão desenhado em linhas, com o fundo removido pelo foco em animais](docs/screenshot-linhas.png)

![Pessoa e animal focados em conjunto; o fundo foi ignorado](docs/screenshot-foco.png)

---

## Transferir e instalar

### 👉 [Transferir a versão mais recente](https://github.com/mamfo/imageline/releases/latest)

1. Na página de Releases, descarregue **`Imageline-<versão>-macOS-universal.zip`**.
2. Descomprima o ficheiro e arraste **`Imageline.app`** para a pasta **Aplicações**.
3. Abra a app. Se o macOS avisar que a app não está notarizada, clique com o botão
   direito no ícone → **Abrir** (só é necessário na primeira vez).

O ZIP é um binário **universal** (Apple Silicon + Intel), assinado localmente
(*ad-hoc*). Requer macOS 14 ou mais recente.

Também pode compilar localmente:

```bash
UNIVERSAL=1 ./scripts/build_app.sh   # cria dist/Imageline.app e os ZIP
open dist/Imageline.app
```

---

## Atualizações

A app verifica se existe uma versão mais recente publicada neste repositório:

- Menu **Imageline → Procurar atualizações…**
- A app consulta a API pública de Releases do GitHub
  (`/repos/mamfo/imageline/releases/latest`) e compara a versão com a versão
  instalada.
- Se houver uma versão nova, pode **Transferir** o ZIP, **Ver no GitHub** ou
  adiar. A versão atual aparece no topo do painel esquerdo e em **Acerca do
  Imageline**.
- Para instalar a atualização, descomprima o novo ZIP e substitua a app na pasta
  Aplicações.

O histórico de versões está em [CHANGELOG.md](CHANGELOG.md).

---

## Como usar

1. **Importe uma fotografia** — botão **Escolher fotografia**, menu
   **Ficheiro → Importar fotografia…** (⌘O), ou arraste um ficheiro para a janela.
   São aceites JPG, PNG, HEIC, TIFF e outros formatos suportados pelo macOS.
2. **Ajuste o traço** no painel esquerdo:
   - **Apenas pessoas e animais** (ligado por omissão) — ignora o fundo e desenha só
     pessoas e animais. Desligue o interruptor para desenhar a fotografia inteira.
   - **Detalhe** — mais linhas e pormenores (40% é um bom ponto de partida).
   - **Suavidade** — curvas mais limpas e redondas (55% por omissão).
   - **Limpeza** — remove riscos, ruído, micro-loops e ilhas pequenas (65% por omissão).
   - **Largura da peça** — 80 a 300 mm (150 mm por omissão).
   - **Espessura da linha** — 0,4 a 3,0 mm (1,4 mm por omissão).
3. Alterne entre **Linhas** e **Original** (⌘1 / ⌘2) para comparar, ou prima
   **Repor** para voltar aos ajustes de desenho iniciais.
4. **Exporte o SVG**:
   - **Exportar SVG para 3D** (⇧⌘E) — contorno preenchido, pronto a extrudar.
   - **Exportar SVG em traço** — um único caminho contínuo, sem preenchimento.

A pré-visualização representa a folha à escala real: a espessura do traço, as
margens e as proporções da fotografia correspondem ao ficheiro exportado.

---

## Os dois formatos de SVG

| | **SVG para 3D** | **SVG em traço** |
|---|---|---|
| Aspeto | Contorno do traço já expandido e preenchido | Linha central, com `stroke` |
| Estrutura | Um `<path>` composto, preenchido com `fill-rule="nonzero"` | Um `<path>` com **um único comando `M`** |
| Fundo | Transparente | Transparente |
| Unidades | Milímetros reais (`width="…mm"`, `viewBox` em mm) | Milímetros reais |
| Ideal para | Tinkercad, Fusion 360, Blender, slicers e extrusão | Edição vetorial, plotters, CAD que expande traços |

Ambos os ficheiros são gerados a partir do mesmo desenho: a linha central é um
único caminho contínuo; o modo 3D limita-se a "encher" esse traço com a espessura
escolhida, usando operações booleanas de caminhos do CoreGraphics para eliminar
sobreposições.

### Imprimir em 3D

1. Exporte **Exportar SVG para 3D**.
2. Importe o SVG no seu programa de modelação (por exemplo, Tinkercad →
   *Importar → SVG*, Fusion 360 → *Inserir → Inserir SVG*, ou Blender → *Importar → SVG*
   como curvas/malha). O contorno já é uma região preenchida e contínua.
3. Extrude a peça entre **2 e 4 mm** de altura.
4. Exporte STL/3MF e coloque na mesa da impressora.

**Conselhos de impressão**

- Uma espessura de **1,2 a 1,6 mm** imprime-se com robustez numa nozzle de 0,4 mm
  (3 a 4 perímetros). Evite linhas abaixo de 0,8 mm em impressões FDM.
- Uma peça só com o contorno extrudado é uma "renda" sólida e resistente mas fina.
  Para maior rigidez, adicione uma base fina (0,6–1 mm) por baixo ou use *brim* no
  slicer.
- O desenho não tem fundo nem cor: o material visível é apenas o traço.

---

## Foco em pessoas e animais

Com **Apenas pessoas e animais** ligado (o modo por omissão), o pipeline começa por
perceber o que está na fotografia e onde:

1. **Deteção semântica** — classificação de imagem (`VNClassifyImageRequest`),
   reconhecimento de animais (`VNRecognizeAnimalsRequest`) e deteção de corpos
   humanos (`VNDetectHumanRectanglesRequest`). Decide se existem pessoas, animais
   ou ambos.
2. **Máscaras por instância** — `VNGenerateForegroundInstanceMaskRequest` separa
   cada sujeito saliente do fundo (pessoas, gatos, cães, leões, morsas, etc.).
3. **Seleção de instâncias** — quando a fotografia tem pessoas e objetos, só ficam
   as instâncias que coincidem com uma pessoa (caixa de corpo ou máscara de
   segmentação de pessoas) ou com um animal. Um carro, edifício ou paisagem ao lado
   do sujeito é descartado. Se a fotografia tiver apenas animais, todas as
   instâncias de primeiro plano são mantidas.
4. **Máscara final** — a união das instâncias é expandida alguns píxeis (para incluir
   pelos, cabelo e contornos) e os contornos fora dessa região são removidos antes
   do traço.
5. **Cache** — a análise é feita uma só vez por fotografia; os sliders de detalhe,
   suavidade, limpeza e espessura reutilizam a máscara, pelo que continuam rápidos.

Se não forem encontradas pessoas nem animais, a app não desenha nada e explica como
resolver: escolher outra fotografia ou desligar **Apenas pessoas e animais**. Se os
sujeitos forem demasiado pequenos ou invulgares para serem isolados, usa caixas de
deteção como recurso de emergência ou pede para desligar o foco.

Tudo acontece localmente no Mac; o Vision não envia nada para a rede.

---

## Porque não há linhas soltas

Depois de aplicada a máscara de assunto (quando o foco está ligado), o pipeline em
[`Sources/ImagelineCore`](Sources/ImagelineCore) garante um único traço fisicamente
ligado:

1. **Extração de contornos** — a fotografia é convertida para tons de cinzento com
   contraste local, seguida de gradiente de Scharr, supressão de não-máximos
   bilinear e histerese adaptativa (estilo Canny). Os limites adaptam-se à
   distribuição de gradientes da própria fotografia.
2. **Esqueletização** — afinamento de Zhang–Suen até uma largura de 1 píxel.
3. **Grafo de píxeis** — extração de ramos entre extremidades e junções; poda de
   esporões curtos e eliminação de componentes pequenas.
4. **Pontes naturais** — todos os componentes restantes são ligados por uma árvore
   geradora mínima (Prim). Em vez de segmentos retos, cada ponte é uma **curva cúbica
   tangente** ao traço nas duas pontas, e prefere unir extremidades livres dos traços.
   O resultado lê-se como continuação da linha, não como um ramo estranho. Lacunas
   mínimas (≤ 1,6 px) fecham por contacto.
5. **Curvas suaves** — suavização, simplificação Ramer–Douglas–Peucker e curvas
   cúbicas de Catmull–Rom, mantendo os pontos de ligação exatos.
6. **Traço de Euler** — os nós de grau ímpar são emparelhados duplicando os caminhos
   mais curtos (geometria sobreposta, invisível). O algoritmo de Hierholzer produz
   então **um único percurso que visita todas as arestas**. É esse percurso que se
   torna o `d` do SVG.

![Traço limpo: ligações curvas, sem paus retos](docs/screenshot-traco-limpo.png)

O resultado é verificado em cada exportação: no modo em traço existe exatamente
**um comando `M`** e todas as linhas pertencem ao mesmo percurso. No modo 3D, o
contorno é normalizado numa única região preenchida.

---

## Dicas para melhores resultados

- **Pessoas e animais bem visíveis** funcionam melhor. O modo de foco ignora o
  fundo, mas os sujeitos devem ter tamanho razoável na fotografia.
- Se quiser desenhar uma paisagem, um objeto ou uma fotografia sem pessoas nem
  animais, desligue **Apenas pessoas e animais**.
- **Fotografias com pouco contraste** tendem a gerar mais textura; reduza o
  **Detalhe** e aumente a **Limpeza**.
- **Cabelo, flores e tecidos muito texturados** geram muitos pequenos contornos.
  Para um aspeto mais minimalista, como o da fotografia de referência, use
  Detalhe ≈ 25–35% e Limpeza ≈ 70–85%.
- **Fotografias escuras ou planas** podem não ter contornos suficientes; a app
  avisa e permite aumentar o Detalhe.
- Se houver dois assuntos muito afastados, a ponte mais curta entre eles pode
  aparecer como uma linha reta; nesse caso enquadre-os mais juntos ou aumente a
  Limpeza para remover elementos distantes.

---

## Limitações

- É arte de **contornos** (linhas de contorno), não sombreado tonal por tramas.
  Zonas sem variação de luminância não geram linhas.
- O foco automático depende do Vision: pessoas e animais comuns (gatos, cães,
  animais selvagens reconhecíveis) são detetados, mas sujeitos muito pequenos,
  escondidos, de costas ou espécies invulgares podem não ser isolados. Nesses casos
  a app avisa e pode desligar-se o foco.
- Com o foco ligado, objetos dentro da silhueta do sujeito (roupa, câmara, flores
  seguradas, mantas) fazem parte do sujeito e podem aparecer no desenho; o fundo
  atrás deles é ignorado.
- Não exporta STL diretamente; exporta SVG vetorial em milímetros, pronto a
  extrudar no software de modelação/slicer à sua escolha.
- A app não está notarizada pela Apple (assinatura local *ad-hoc*).

---

## Publicar uma nova versão

O repositório está preparado para lançar versões com um único comando:

```bash
# 1. Atualize o CHANGELOG.md e faça commit das alterações (árvore limpa)
# 2. Publique a nova versão
./scripts/release.sh 1.0.1
```

O que acontece:

1. `scripts/release.sh` atualiza `CFBundleShortVersionString` e incrementa
   `CFBundleVersion` em `Resources/Info.plist`, cria o commit `Release v1.0.1`
   e a tag anotada `v1.0.1`.
2. Compila a app **universal**, envia `main` + tag para o GitHub e publica a
   **GitHub Release** `v1.0.1` com o ficheiro
   `Imageline-1.0.1-macOS-universal.zip` e notas de versão.
3. Em paralelo, o workflow [`.github/workflows/release.yml`](.github/workflows/release.yml)
   arranca com o push da tag e volta a compilar a app universal, a correr
   `swift run -c release ImagelineChecks` e a atualizar a mesma release de forma
   idempotente (útil como verificação de CI e como fallback se publicar a partir
   de outra máquina sem `gh` autenticado).
4. A release fica imediatamente disponível em
   [`/releases/latest`](https://github.com/mamfo/imageline/releases/latest) e a
   verificação de atualizações dentro da app passa a anunciá-la.

Também é possível correr o workflow manualmente em **Actions → Release → Run
workflow** (gera o artefacto, sem publicar release).

---

## Desenvolvimento

Construída em **Swift + AppKit + CoreGraphics**, sem dependências externas e sem
necessidade de Xcode (basta o Xcode Command Line Tools com Swift 5.9+; testada com
Swift 6.4 no macOS 27).

```bash
# Compilar, assinar localmente e criar dist/Imageline.app + ZIP
./scripts/build_app.sh

# Binário universal (Apple Silicon + Intel) para distribuição
UNIVERSAL=1 ./scripts/build_app.sh

# Verificações automáticas do motor (85 verificações, sem XCTest)
swift run ImagelineChecks

# Gerar o ícone (Pillow + iconutil)
python3 scripts/make_icon.py
```

O verificador inclui ainda um teste opcional com fotografias reais:

```bash
mkdir -p /tmp/imageline-probe
IMAGELINE_TEST_PHOTO=/caminho/para/fotos \
IMAGELINE_OUTPUT_DIR=/tmp/imageline-probe \
swift run -c release ImagelineChecks
```

Este teste escreve, por cada fotografia, o SVG em traço, o SVG para 3D e uma
pré-visualização PNG.

### Estrutura

```
Sources/
  ImagelineCore/         Motor independente da interface
    Geometry.swift       Vec2, segmentos, curvas, RDP, Catmull–Rom
    ImageProcessor.swift Cinzento, contraste local, Canny/Scharr, Zhang–Suen
    SubjectIsolation.swift Deteção Vision de pessoas/animais e máscara de foco
    LineTracer.swift     Grafo, poda, pontes MST, traço de Euler, ligação
    LineArtist.swift     Definições, resultado e orquestração
    SVGExporter.swift    SVG em traço e contorno preenchido (CGPath.normalized)
    ImageLoader.swift    Leitura via ImageIO com orientação EXIF
  ImagelineApp/          Interface AppKit (janela, painel, pré-visualização)
    UpdateChecker.swift  Verificação de versões na API de Releases do GitHub
Tests/ImagelineChecks/   Verificador sem dependências
Resources/               Info.plist e ícone
scripts/                 build_app.sh, release.sh e make_icon.py
.github/workflows/       release.yml (build universal + GitHub Release)
docs/                    Capturas de ecrã (início, linhas, foco, traço limpo)
CHANGELOG.md             Histórico de versões
```

### Privacidade

Todo o processamento das fotografias acontece localmente no Mac. A única ligação
à rede é efetuada quando o utilizador escolhe **Procurar atualizações…**, que
consulta a API pública do GitHub.
