# Imageline

**Uma fotografia. Uma só linha. Só o essencial.**

[![Release](https://github.com/mamfo/imageline/actions/workflows/release.yml/badge.svg)](https://github.com/mamfo/imageline/actions/workflows/release.yml)
[![Última versão](https://img.shields.io/github/v/release/mamfo/imageline?label=vers%C3%A3o)](https://github.com/mamfo/imageline/releases/latest)
[![Transferências](https://img.shields.io/github/downloads/mamfo/imageline/total)](https://github.com/mamfo/imageline/releases)

App nativa para macOS que transforma uma fotografia num desenho de **contornos
essenciais** — silhueta, rosto e poucos traços que definem a pessoa ou o animal —
e exporta o resultado em SVG pronto a imprimir em 3D.

- **Três estilos:** **Essencial** (um só traço contínuo com o essencial),
  **Contornos** (traça os contornos reais do sujeito — cabelo, rosto, roupa,
  braços e mãos — também num só traço contínuo) ou **Gravura** (preto e branco,
  com manchas cheias, cortes brancos e raios de fundo).
- **Só pessoas e animais:** o fundo é ignorado e a peça é enquadrada no sujeito
  (Vision, 100% local), sem margens vazias.
- **Só contornos principais:** silhueta limpa + rosto legível + até 3 grandes
  traços internos por omissão. Sem textura, sem ramos estranhos, sem pontes retas.
- **Um único traço contínuo** no estilo Essencial; na Gravura, formas fechadas
  preenchidas. Ambos exportam SVG pronto a imprimir em 3D.

![Ecrã inicial do Imageline](docs/screenshot-inicio.png)

![Retrato essencial: rosto, cabelo e poucos traços internos](docs/screenshot-essencial-pessoa.png)

![Animal essencial: silhueta, olhos, nariz, boca e orelhas](docs/screenshot-essencial-animal.png)

![Pessoa e animal focados em conjunto; fundo ignorado](docs/screenshot-essencial-conjunto.png)

![Contornos: cabelo, rosto, roupa e braços traçados num só caminho](docs/screenshot-contornos.png)

![Gravura preto e branco: manchas pretas, cortes brancos e raios](docs/screenshot-gravura.png)

*(As imagens de saída do motor são reais, com os valores por omissão.)*

---

## Transferir e instalar

### 👉 [Transferir a versão mais recente](https://github.com/mamfo/imageline/releases/latest)

1. Na página de Releases, descarregue **`Imageline-<versão>-macOS-universal.zip`**.
2. Descomprima e arraste **`Imageline.app`** para a pasta **Aplicações**.
3. Abra a app. Se o macOS avisar que a app não está notarizada, clique com o botão
   direito no ícone → **Abrir** (só na primeira vez).

O ZIP é um binário **universal** (Apple Silicon + Intel), assinado localmente
(*ad-hoc*). Requer macOS 14 ou mais recente.

Compilar localmente:

```bash
UNIVERSAL=1 ./scripts/build_app.sh   # cria dist/Imageline.app e os ZIP
open dist/Imageline.app
```

---

## Atualizações

- **Automáticas (ligadas por omissão):** ao abrir a app e a cada 6 horas é feita
  uma verificação silenciosa à última Release pública. Se houver versão nova, o
  ZIP é transferido, verificado (SHA-256 publicado pelo GitHub + assinatura) e
  instalado por cima da app, sem pedir autorização. Se ainda não tiver uma
  fotografia aberta, a app reabre já na versão nova; se estiver a trabalhar, a
  versão nova fica instalada e é usada na próxima abertura, sem interromper a
  sessão.
- Menu **Imageline → Atualizações automáticas**: liga/desliga as verificações
  automáticas. Desligado, só atualiza quando pedir manualmente.
- Menu **Imageline → Procurar atualizações…**: verificação manual. Se houver
  versão nova, **Atualizar agora** transfere e instala sem passar pelo browser;
  também pode abrir a página no GitHub ou adiar.
- A versão instalada aparece no topo do painel esquerdo.
- A pasta onde a app está instalada tem de permitir escrita (por exemplo,
  **Aplicações** para um administrador). Se não permitir, a atualização
  automática falha em silêncio e a verificação manual sugere transferir o ZIP do
  GitHub.
- O aviso do macOS na **primeira** abertura de uma app ad-hoc (clique com o
  botão direito → **Abrir**) continua a ser necessário por não estar notarizada;
  depois de instalada, as atualizações automáticas substituem a app por uma
  cópia sem quarentena e não voltam a pedir essa autorização.

Histórico completo em [CHANGELOG.md](CHANGELOG.md).

---

## Como usar

1. **Importe uma fotografia** — botão **Escolher fotografia**, menu
   **Ficheiro → Importar fotografia…** (⌘O), ou arraste um ficheiro para a janela.
2. **Ajuste no painel esquerdo:**
   - **Estilo — Essencial / Contornos / Gravura:** escolha entre a linha
     essencial contínua, o traço dos contornos reais do sujeito e a gravura
     preto e branco.
   - **Apenas pessoas e animais** (ligado por omissão) — ignora o fundo, enquadra
     a peça no sujeito e desenha só pessoas e animais. Desligue para desenhar a
     fotografia inteira, com o enquadramento original.
   - **Detalhe** — no estilo Essencial, quantos grandes traços internos são
     acrescentados: **0%** = só silhueta + rosto; **40%** (por omissão) = +3;
     **100%** = +8. No estilo Contornos controla quantas arestas reais entram
     (0% = traço mais limpo, 100% = mais pormenores). Na Gravura controla os
     traços de contorno que entram na composição.
   - **Suavidade** — curvas mais limpas e redondas (55% por omissão).
   - **Limpeza** — remove esporões, micro-loops e componentes pequenas (65%).
   - **Largura da peça** — 80 a 300 mm (150 mm por omissão).
   - **Espessura da linha** — 0,4 a 3,0 mm (1,4 mm por omissão).
3. Alterne **Linhas / Original** (⌘1 / ⌘2) para comparar; **Repor** volta aos
   valores iniciais.
4. **Exporte:**
   - **Exportar SVG para 3D** (⇧⌘E) — contorno preenchido, pronto a extrudar.
   - **Exportar SVG em traço** — um único caminho contínuo, sem preenchimento.
   - No estilo **Gravura**, os botões passam a **Exportar gravura para 3D**
     (formas pretas cheias, `fill-rule="evenodd"`) e **Exportar contornos**
     (contornos vetoriais sem preenchimento).

---

## Modo Essencial (v1.4.0)

O desenho não é uma rede de arestas nem uma máscara vazia: é construído apenas
com o que define a pessoa ou o animal.

1. **Enquadramento no sujeito** — com o foco ligado, a peça é recortada à volta
   das pessoas/animais detetados (com uma pequena margem). O desenho preenche a
   largura pedida e os rostos ficam grandes o suficiente para o traço grosso ser
   legível. O botão **Original** mostra a mesma região enquadrada.
2. **Silhueta limpa** — o contorno da máscara de assunto do Vision (pessoa ou
   animal), suavizado com um blur da máscara e simplificado. Se o sujeito estiver
   cortado pela borda da fotografia, o contorno fica aberto em vez de desenhar
   uma linha reta de moldura.
3. **Rosto humano pensado para traço grosso** — pontos faciais do Vision
   (`VNDetectFaceLandmarksRequest`): contorno do rosto, sobrancelhas em arco, olhos
   como pálpebra superior, nariz em linha contínua e boca como arco do lábio
   inferior. Nada de olhos ovais fechados ou lábios em anel, que com uma linha de
   1,4 mm se transformavam em borrões. Com óculos escuros, os olhos não são
   desenhados por baixo das lentes.
4. **Rosto do animal** — `VNDetectAnimalBodyPoseRequest`: olhos, nariz, boca e
   interior das orelhas (cães, gatos, leões, leopardos, etc.). A silhueta define
   o corpo e a cabeça.
5. **Até 3 grandes traços internos** (por omissão), escolhidos entre os
   componentes de contorno com maior tamanho e amplitude — roupa, braço, mão,
   objetos segurados, dobras principais. Tudo o resto é descartado. As arestas
   dentro dos rostos detetados são suprimidas para nunca competirem com os traços
   faciais (por exemplo, lentes de óculos ou sombras). O controlo **Detalhe**
   permite de 0 a 8.
6. **Ligações naturais** — os poucos componentes são unidos por curvas cúbicas
   tangentes ao traço, que preferem extremidades livres. O resultado é um único
   percurso (traço de Euler), sem "paus" retos nem linhas soltas.

Os traços semânticos (silhueta, rosto humano/animal) são protegidos da poda e não
contam para o limite de traços internos.

---

## Contornos (v1.7.0)

O estilo **Contornos** traça o desenho pelas linhas reais da fotografia em vez
de o reduzir à silhueta e ao rosto:

1. **Deteção de arestas** — o detector Canny–Scharr interno encontra as linhas
   de contraste da imagem.
2. **Só o sujeito** — as arestas fora da máscara de pessoas/animais são
   descartadas; o enquadramento automático no sujeito mantém-se.
3. **Traço de contornos** — cabelo, perfil, roupa, punhos, braços, mãos e
   dobras entram como linhas finas; em vez de escolher só 3 traços internos como
   no Essencial, ficam todos os contornos que sobrevivem à limpeza.
4. **Limpeza e ligação** — esporões curtos, micro-loops e ruído pequeno são
   removidos conforme o **Detalhe** e a **Limpeza**; os fragmentos restantes são
   ligados por curvas tangentes e um traço de Euler: **um único caminho
   contínuo**, sem linhas soltas.
5. **Exportação igual à do Essencial** — **Exportar SVG para 3D** (contorno
   preenchido) ou **Exportar SVG em traço** (um só caminho, sem preenchimento).

É a escolha indicada quando as pessoas se abraçam ou tocam, quando os rostos
estão de perfil, inclinados ou escondidos, ou quando queres cabelo, roupa e mãos
desenhados. Para um traço mais limpo, baixe o **Detalhe** (por exemplo 35–45%) ou
suba a **Limpeza**; para mais pormenores, aumente o **Detalhe** (65–80%). Se as
linhas ficarem muito juntas, reduza a **Espessura da linha** (0,8–1,0 mm).

---

## Gravura preto e branco (v1.5.0)

O estilo **Gravura** cria uma ilustração de aspeto linoleogravura / carimbo, em
preto puro sobre branco, a partir da mesma fotografia:

1. **Manchas pretas** — as zonas escuras do sujeito (cabelo, fato, sombras fortes)
   passam a formas pretas cheias; a pele e a roupa clara ficam brancas. O limiar
   é adaptado automaticamente à fotografia (Otsu), limitado para manter o aspeto
   gráfico.
2. **Cortes brancos** — sulcos ondulados e tracejados são “escavados” dentro das
   manchas pretas, como numa gravura talhada à mão; as arestas reais da imagem
   também abrem cortes finos onde existem.
3. **Traço preto** — a silhueta, o rosto humano/animal e os grandes traços
   internos do motor Essencial são desenhados a preto espesso.
4. **Raios de fundo** — um halo de raios pretos irradia por trás do sujeito, sem
   tocar na silhueta nem atravessar os rostos.
5. **Vetorização** — o resultado é convertido em contornos fechados e exportado
   como um caminho composto preenchido com a regra *even-odd* (os cortes brancos
   são buracos reais no preto). O botão **Exportar contornos** dá o mesmo desenho
   sem preenchimento, apenas linhas.

A peça tem uma margem de respiro maior na Gravura (7,5% do sujeito) para os raios
terem espaço. O botão **Original** continua a mostrar a mesma região enquadrada.

**Dicas:** a Gravura funciona melhor com contraste claro entre pele/roupa clara e
cabelo/peças escuras; sujeitos muito escuros ficam com grandes manchas pretas
cortadas pelos sulcos, e sujeitos muito claros ficam sobretudo com contornos e
raios. Ajuste a **Espessura da linha** para engrossar ou afinar contornos, cortes
e raios em conjunto.

---

## Foco em pessoas e animais

Com **Apenas pessoas e animais** ligado, o pipeline começa por perceber o que está
na fotografia e onde:

- **Deteção semântica** — classificação de imagem, reconhecimento de animais e
  deteção de corpos humanos. Decide se existem pessoas, animais ou ambos.
- **Máscaras por instância** — `VNGenerateForegroundInstanceMaskRequest` separa
  cada sujeito saliente do fundo.
- **Seleção de instâncias** — numa foto com pessoa e carro, só a pessoa é mantida;
  com pessoa e animal, ambos. Uma caixa de animal com baixa confiança só conta se o
  classificador confirmar ou a confiança for ≥ 0,75.
- **Cache** — a análise (máscaras, rostos, poses) é feita uma única vez por
  fotografia; os sliders reutilizam-na.

Se não forem encontradas pessoas nem animais, a app explica e sugere escolher
outra fotografia ou desligar o foco. Tudo acontece localmente no Mac.

---

## Os dois formatos de SVG

| | **SVG para 3D** | **SVG em traço** |
|---|---|---|
| Estilo Essencial / Contornos | Contorno do traço expandido e preenchido (`nonzero`) | Linha central: um `<path>` com **um único comando `M`** |
| Estilo Gravura | Formas fechadas preenchidas, com buracos brancos (`evenodd`) | Contornos vetoriais das formas, sem preenchimento |
| Fundo | Transparente | Transparente |
| Unidades | Milímetros reais (`width="…mm"`, `viewBox` em mm) | Milímetros reais |
| Ideal para | Tinkercad, Fusion 360, Blender, slicers e extrusão | Edição vetorial, plotters, CAD que expande traços |

### Imprimir em 3D

1. Exporte **Exportar SVG para 3D**.
2. Importe no programa de modelação (Tinkercad → *Importar → SVG*, Fusion 360 →
   *Inserir → Inserir SVG*, Blender → *Importar → SVG*).
3. Extrude entre **2 e 4 mm**.
4. Exporte STL/3MF para o slicer.

**Conselhos:** use linhas de **1,2–1,6 mm** com nozzle de 0,4 mm; para maior
rigidez, adicione uma base fina (0,6–1 mm) ou *brim* no slicer.

---

## Porque não há linhas soltas

1. **Silhueta e traços semânticos** são rasterizados para o mesmo esqueleto de
   trabalho dos contornos internos.
2. **Poda** — esporões curtos, micro-loops e componentes pequenas são removidos,
   exceto os traços protegidos (silhueta/rosto).
3. **Seleção** — só os melhores traços internos (tamanho × amplitude) entram.
4. **Pontes naturais** — árvore geradora mínima (Prim); cada ponte é uma curva
   cúbica tangente ao traço nas duas pontas. Lacunas mínimas fecham por contacto.
5. **Curvas suaves** — suavização, Ramer–Douglas–Peucker e Catmull–Rom.
6. **Traço de Euler** — nós de grau ímpar são emparelhados duplicando caminhos
   (geometria sobreposta, invisível); Hierholzer produz **um único percurso**. É
   esse percurso que se torna o `d` do SVG em traço. No modo 3D, o contorno é
   normalizado numa única região preenchida.

---

## Dicas e limitações

- Funciona melhor com **um sujeito principal** e, para rostos humanos, com o rosto
  **visível de frente ou três quartos** — é quando o Vision fornece os pontos
  faciais (olhos, nariz, boca).
- Rostos de perfil, de costas ou tapados (por exemplo, por uma máquina fotográfica)
  ficam definidos pela silhueta e pelos grandes traços internos.
- Animais: cães, gatos, leões, leopardos e quadrúpedes semelhantes recebem olhos,
  nariz, boca e orelhas; animais muito diferentes (morsas, aves) ficam com
  silhueta + traços internos.
- Se o sujeito estiver cortado pela borda da fotografia, o contorno fica aberto
  nessa borda.
- **Detalhe 0%** dá o aspeto mais minimalista (silhueta + rosto); aumente se quiser
  mais roupa/cabelo/objetos.
- Na **Gravura**, a quantidade de preto depende do contraste da fotografia: pele e
  roupa claras contra cabelo/peças escuras dão o resultado mais próximo do exemplo
  de referência. Para imprimir em 3D as formas pretas separadas (por exemplo, os
  raios), use uma base fina comum ou uma brim no slicer.
- É arte de contornos/gravura, não sombreado tonal; não exporta STL diretamente; a
  app não está notarizada.

---

## Publicar uma nova versão

```bash
# 1. Atualize o CHANGELOG.md e faça commit (árvore limpa)
# 2. Publique
./scripts/release.sh 1.3.1
```

O script atualiza `CFBundleShortVersionString`/`CFBundleVersion`, cria o commit e
a tag `vX.Y.Z`, compila a app universal, envia `main` + tag e publica a GitHub
Release com o ZIP. O workflow
[`.github/workflows/release.yml`](.github/workflows/release.yml) recompila e
atualiza a mesma release de forma idempotente quando há runner disponível.

---

## Desenvolvimento

Swift + AppKit + CoreGraphics + Vision, sem dependências externas e sem Xcode
(basta Xcode Command Line Tools com Swift 5.9+).

```bash
./scripts/build_app.sh               # build nativo + dist/Imageline.app + ZIP
UNIVERSAL=1 ./scripts/build_app.sh   # binário universal
swift run ImagelineChecks            # 114 verificações automáticas
python3 scripts/make_icon.py         # ícone
```

Teste opcional com fotografias reais:

```bash
IMAGELINE_TEST_PHOTO=/caminho/para/fotos \
IMAGELINE_OUTPUT_DIR=/tmp/imageline-probe \
swift run -c release ImagelineChecks
```

### Estrutura

```
Sources/
  ImagelineCore/
    Geometry.swift          Vec2, segmentos, RDP, Catmull–Rom
    ImageProcessor.swift    Cinzento, Canny/Scharr, Zhang–Suen
    SubjectIsolation.swift  Vision: pessoas/animais, silhueta, rostos/poses
    LineTracer.swift        Grafo, poda, seleção essencial, pontes curvas, Euler
    LineArtist.swift        Silhueta, rasterização semântica, orquestração
    EngravingArtist.swift   Gravura: manchas, cortes brancos, raios, vetorização
    SVGExporter.swift       SVG em traço e contorno preenchido
    ImageLoader.swift       Leitura via ImageIO com orientação EXIF
  ImagelineApp/
    AppDelegate.swift       Janela, menu, atualizações automáticas/manuais
    UpdateChecker.swift     Consulta à Release pública + comparação de versões
    UpdateInstaller.swift   Descarrega, verifica (SHA-256/assinatura) e instala
    ...                     Interface AppKit (painel, pré-visualização)
Tests/ImagelineChecks/      Verificador sem dependências
scripts/                    build_app.sh, release.sh, make_icon.py
.github/workflows/          release.yml
docs/                       Capturas e exemplos de saída
```

### Privacidade

As fotografias e o Vision são processados localmente. As únicas ligações à rede
são a consulta à API pública do GitHub e a transferência do ZIP quando há uma
atualização (automática ou manual).
