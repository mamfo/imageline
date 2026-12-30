# Alterações

Todas as versões publicadas têm uma tag `vX.Y.Z` e uma release no GitHub com a app
universal (Apple Silicon + Intel) pronta a transferir.

## [1.7.0] — 2026-12-30

### Novo — estilo Contornos

- **Terceiro estilo: Contornos.** Traça o desenho pelas linhas reais da
  fotografia — cabelo, perfil, roupa, punhos, braços, mãos e dobras — em vez de
  o reduzir à silhueta e a três traços internos. As arestas Canny–Scharr dentro
  da máscara de pessoas/animais passam pelo mesmo pipeline de limpeza, pontes
  tangentes, suavização e traço de Euler: continua a ser **um único caminho
  contínuo, sem linhas soltas**.
- O seletor de estilo no painel passa a ter três opções: **Essencial |
  Contornos | Gravura**. O **Detalhe** controla a quantidade de arestas reais no
  estilo Contornos; a **Limpeza** remove ruído pequeno e a **Espessura da linha**
  ajuda quando há linhas muito juntas.
- Exportação igual à do Essencial: **SVG para 3D** (contorno preenchido) e
  **SVG em traço** (um só caminho).
- **Rostos mais pequenos em fotografias altas:** o filtro de tamanho mínimo do
  `VNDetectFaceLandmarksRequest` passou a ser medido em píxeis de trabalho (18 px)
  em vez de 12% da altura da imagem. Rostos com ~9% da altura (fotografias de
  corpo inteiro, casais abraçados, planos afastados) passam a receber olhos,
  sobrancelhas, nariz e boca no Essencial e na Gravura.
- **114 verificações automáticas** (incluindo o estilo Contornos).

## [1.6.0] — 2026-12-30

### Novo — atualizações automáticas

- **Verificação automática silenciosa** ao abrir a app e a cada 6 horas. Se
  houver versão nova no GitHub, o ZIP é transferido, verificado e instalado por
  cima da app, **sem pedir autorização**.
- **Sem interrupções:** se a app estiver sem fotografia aberta, reabre já na
  versão nova; se estiver a trabalhar numa fotografia, a versão nova fica
  instalada no disco e é usada na próxima abertura.
- **Verificação do ficheiro:** compara o SHA-256 publicado pela API de Releases
  do GitHub com o ZIP transferido, confirma que a app extraída tem o mesmo
  identificador e a versão da Release, e valida a assinatura com `codesign`
  antes de substituir a aplicação. A troca é feita por renomeação atómica na
  mesma pasta, com reversão automática em caso de erro.
- **Substituição sem browser:** no menu **Imageline → Procurar atualizações…**,
  o botão **Atualizar agora** transfere, instala e reabre a app; deixou de abrir
  o ZIP no browser.
- **Menu Imageline → Atualizações automáticas** (ligado por omissão) permite
  desligar as verificações automáticas; nesse caso só atualiza quando pedir
  manualmente.
- A pasta da app tem de permitir escrita; se não permitir, a atualização
  automática falha em silêncio e a verificação manual sugere transferir o ZIP.
- O aviso de quarentena do macOS na primeira abertura de uma app ad-hoc mantém-se
  (não há notarização Apple); as atualizações seguintes já não passam pelo
  browser nem pelo aviso.

## [1.5.0] — 2026-12-30

### Novo — estilo Gravura (preto e branco)

- **Segundo estilo exportável**, ao lado do Essencial: uma ilustração de aspeto
  linoleogravura / carimbo, em preto puro sobre branco, a partir da mesma
  fotografia.
- No painel **Desenho** há agora um seletor **Essencial | Gravura**. A escolha
  aplica-se à pré-visualização e à exportação.
- **Como é construída:**
  - Manchas pretas a partir das zonas escuras do sujeito (cabelo, fato, sombras
    fortes), com limiar adaptativo Otsu limitado para manter o aspeto gráfico;
  - cortes brancos ondulados e tracejados “escavados” nas manchas, mais os cortes
    finos vindos das arestas reais da imagem;
  - traço preto espesso da silhueta, do rosto humano/animal e dos grandes traços
    internos do motor Essencial;
  - raios de fundo em halo por trás do sujeito, sem tocar na silhueta nem
    atravessar os rostos;
  - vetorização em contornos fechados, preenchidos com regra `even-odd`
    (os cortes brancos são buracos reais no preto).
- **Exportação:** no estilo Gravura, o botão principal passa a **Exportar gravura
  para 3D** — um `<path>` preenchido com `fill-rule="evenodd"`, em milímetros,
  pronto a extrudar. O botão secundário **Exportar contornos** dá o mesmo desenho
  sem preenchimento. Os nomes de ficheiro sugeridos passam a `-gravura-3d.svg` e
  `-gravura-contornos.svg`.
- O painel mostra estatísticas próprias da Gravura (formas fechadas e percentagem
  de tinta) e o rodapé/atalhos adaptam-se ao estilo escolhido.
- **108 verificações automáticas** (incluindo formas fechadas, regra even-odd e
  rejeição de fotografias sem pessoas/animais no modo focado).

## [1.4.0] — 2026-12-30

### Alterado — retratos essenciais legíveis com traço grosso

- **Enquadramento automático no sujeito.** Com o foco em pessoas e animais
  ligado, a peça passa a ser recortada à volta do sujeito (com uma pequena
  margem) em vez de manter o fundo vazio da fotografia. O desenho preenche a
  largura pedida, os rostos ficam maiores e o traço de 1,4 mm deixa de tapar os
  pormenores. O botão **Original** mostra a mesma região enquadrada e a
  exportação SVG usa o novo formato (a peça fica mais alta ou mais larga conforme
  o sujeito).
- **Rosto humano redesenhado para linha espessa.** As regiões do Vision são
  maioritariamente anéis finos que, a 1,4 mm, colapsavam em borrões (olhos como
  óculos escuros, lábios em bolha, nariz em laço). Agora usam-se apenas arcos
  abertos e bem separados:
  - sobrancelhas: só o arco superior;
  - olhos: pálpebra superior em arco (sem elipse fechada);
  - nariz: uma linha contínua do dorso à base, sem fechar o anel;
  - boca: só o arco do lábio inferior (sorriso ou linha neutra);
  - contorno do rosto: mantém-se.
- **Arestas internas dentro dos rostos suprimidas.** As lentes de óculos
  escuros, sombras dos olhos ou textura do focinho deixam de poder ser escolhidas
  como “traços internos” (antes, num retrato com óculos de sol, aparecia uma
  oval gigante no lugar do olho).
- **Silhueta mais calma.** Blur da máscara reforçado (sigma 4 px no referencial
  de 640 px) para curvas redondas e sem dentes de serra; a suavização e a
  simplificação dos traços também aumentaram ligeiramente.
- O foco continua a ser unido por curvas tangentes e por um único traço de Euler.

## [1.3.1] — 2026-12-30

### Corrigido

- **Crash ao arrastar uma fotografia para a janela.** O ecrã de boas-vindas
  (“Largar para importar”) guardava o estado gráfico pelo `CGContext` mas
  restaurava-o pela pilha do `NSGraphicsContext`, que estava vazia — o macOS
  abortava a app com `Attempt to pop an empty graphics context stack` no momento
  em que a sobreposição era desenhada. Agora usa a mesma pilha para guardar e
  restaurar, e o arrasto importa a fotografia normalmente.

## [1.3.0] — 2026-12-30

### Alterado — modo Essencial

- **Só contornos principais.** O desenho deixa de ser a rede completa de arestas
  (que enchia a imagem de ramos e textura) e passa a ser construído a partir de:
  1. **Silhueta limpa** da máscara de assunto do Vision (corpo/cabeça inteiros,
     suavizada e sem fechar arestas nos limites da fotografia).
  2. **Rosto humano** a partir dos pontos faciais do Vision: contorno do rosto,
     sobrancelhas, olhos em amêndoa, nariz em U e lábios. Se a pessoa usar óculos
     escuros, os olhos não são desenhados por baixo das lentes.
  3. **Rosto do animal** a partir do `VNDetectAnimalBodyPoseRequest`: olhos, nariz,
     boca e interior das orelhas (cães, gatos, leões, leopardos, etc.).
  4. Até **3 grandes traços internos** por omissão (roupa, cabelo, objetos
     segurados), escolhidos por tamanho e amplitude e não por textura.
- O controlo **Detalhe** passa a definir quantos grandes traços internos são
  acrescentados: **0%** = só silhueta + rosto; **40%** = +3; **100%** = +8.
- Os traços semânticos (silhueta, rosto humano/animal) são protegidos da poda e
  nunca contam para o limite de traços internos.
- As ligações entre estes poucos componentes continuam a ser curvas tangentes ao
  traço, pelo que o resultado é um único caminho contínuo, sem "paus" retos.
- Silhueta pré-suavizada (blur ligeiro da máscara) para curvas mais redondas.

## [1.2.0] — 2026-12-29

### Corrigido

- **Pontes entre contornos deixaram de ser segmentos retos.** As ligações são agora
  curvas cúbicas que saem e chegam tangentes ao traço, dando continuidade às linhas
  em vez de "paus" ou ramos em T que pareciam linhas soltas/estranhas.
- As pontes preferem unir **extremidades livres** dos traços (quando o custo não é
  muito maior), em vez de pontos interiores aleatórios.
- Gaps mínimos (≤ 1,6 píxeis) são fechados como contacto; restantes são curvos.
- Poda mais forte de esporões, micro-loops junto a junções e componentes pequenas.
- Novos valores por omissão, mais limpos: **Detalhe 40%**, **Suavidade 55%**,
  **Limpeza 65%**.
- Falso positivo de animal corrigido: uma caixa de animal com baixa confiança (por
  exemplo, "Dog" a 0,57 numa pessoa sentada) só conta como animal se o
  classificador confirmar ou a confiança for ≥ 0,75.

## [1.1.0] — 2026-12-29

### Adicionado

- **Foco em pessoas e animais** (ativo por omissão): o fundo da fotografia é
  ignorado e só as pessoas e os animais são desenhados.
- Deteção local com o framework **Vision** da Apple:
  - máscaras de primeiro plano por instância para silhuetas limpas de cada sujeito;
  - classificação de imagem e reconhecimento de animais para decidir se existem
    pessoas e/ou animais;
  - deteção de corpo humano e segmentação de pessoas para selecionar as instâncias
    corretas e descartar objetos (por exemplo, um carro ao lado da pessoa);
  - expansão ligeira da máscara para manter pelos, cabelo e contornos.
- Interruptor **Apenas pessoas e animais** no painel de desenho. Pode ser desligado
  para voltar a desenhar a fotografia inteira.
- Chip de foco no resultado: **Pessoas**, **Animais** ou **Pessoas e animais**.
- Mensagens próprias quando a fotografia não tem pessoas nem animais, ou quando não
  é possível isolá-los.
- A análise do assunto é feita uma única vez por fotografia e reutilizada em todos
  os ajustes, pelo que alterar os sliders continua a ser rápido.

### Alterado

- A janela abre centrada no ecrã onde está o ponteiro do rato (evita abrir num ecrã
  secundário em configurações com vários monitores).
- Layout do painel esquerdo compactado para acomodar o novo interruptor.

## [1.0.0] — 2026-12-29

### Adicionado

- App nativa para macOS (AppKit + CoreGraphics) para transformar fotografias em
  desenhos de linhas.
- Importação por botão, menu (⌘O), associação de ficheiros e arrastar e largar.
- Pré-visualização em direto com alternância **Linhas / Original** (⌘1 / ⌘2).
- Ajustes de **Detalhe**, **Suavidade**, **Limpeza**, **Largura da peça** e
  **Espessura da linha**.
- Exportação **SVG para 3D** (contorno preenchido) e **SVG em traço** (um único
  comando `M`).
- Pipeline de contornos com suavização, pontes mínimas por árvore geradora mínima
  e traço de Euler — sem linhas soltas.
- Verificação de atualizações integrada: **Imageline → Procurar atualizações…**.
- Workflow de GitHub Actions que compila a app universal, corre as verificações e
  publica a release com o ficheiro ZIP.
- Script `scripts/release.sh` para preparar e enviar uma nova versão.
- Interface e documentação em português.
