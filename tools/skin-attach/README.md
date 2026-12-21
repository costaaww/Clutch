# Acessórios com o tema das skins

Scripts que geram os modelos `w_vg_at_<peça>_<tema>.ydr` (em `server-data/resources/[pvp]/pvp/stream/attach`) e os dados de `shared/weaponattach.lua`.

Precisa do Blender 5.3 e do addon Sollumz 2.9.1 (instalado como extensão; as dependências instalam-se sozinhas na primeira vez).
Os scripts usam uma pasta de trabalho fixa (a `scratchpad` onde foram escritos): ao correr noutra máquina, troca esse caminho no topo de cada script.

Ordem:

1. `extract.py -- <pasta van>`: tira do GTA (D:\GTAV) os modelos originais das armas e dos acessórios (para os ossos de encaixe).
2. `measure.py`: mede em cada uma das 50 skins onde encaixa cada acessório (raios contra a malha) e grava `anchors.json`.
3. `node spec.js`: diz que peças cada tema precisa (`spec.json`).
4. `build.py -- <out> <tema...>`: modela as peças (`parts.py`), aplica os materiais da skin do tema e exporta .ydr (Sollumz, nativo gen8). Grava `bounds.json`.
5. `ytyp.py -- <out>`: cria `clutch_attach.ytyp` (um archetype por peça, com a textura `vgt_<tema>`).
6. `node genlua.js`: escreve `shared/weaponattach.lua`.
7. `ytd.py` + `render.py`: imagens de pré-visualização (EEVEE) de uma skin com as peças.

Corre-se com `blender -b -P <script> -- <argumentos>`.
