# ox_inventory Grid (base: ox_inventory 2.47.9, ESX)

Inventário em grelha (largura x altura) mantendo a API de slots do ox_inventory. Configuração em `data/grid.lua`.

## Como funciona
- `slot` = célula âncora (canto superior esquerdo) do item. `x,y` derivam de `slot` e da largura da grelha.
- Tamanho do item: `size = { w, h }` em `data/items.lua` (prioridade: `size` > `Grid.itemSizes` > armas `weaponSize` > `defaultSize`). `rotate = false` desativa rotação.
- Só a rotação (`r = 1`) é guardada no JSON do inventário. **Sem alterações à base de dados.**
- Itens antigos migram sozinhos ao carregar (`Grid.normalize`): colisões são re-colocadas; se não couberem a grelha cresce em altura (`expandOnOverflow`).
- O servidor valida tudo (limites, colisões, rotação 0/1, stacks, swaps, locks por inventário e slot). A NUI só mostra previews.
- Stash/baú: `grid = { width = 10, height = 8 }` opcional em `data/stashes.lua`/`exports.ox_inventory:RegisterStash`.

## Itens
```lua
['water']    = { label='Água', weight=500, size={1,2}, client={ status={thirst=200000}, usetime=2500,
                 sound={ name='Drink_Water', set='HUD_FRONTEND_DEFAULT_SOUNDSET' } } },
['notepad']  = { label='Bloco de notas', weight=100, size={1,1}, editable=true },  -- etiqueta/nota editável (menu de contexto)
['backpack'] = { label='Mochila', weight=500, size={3,3}, stack=false, container=true,
                 containerWidth=6, containerHeight=5, containerWeight=20000, containerBlacklist={'backpack'} },
```
Containers em `data/items.lua` também funcionam pelo formato antigo de `Items.containers`. Containers dentro de containers estão bloqueados.

## Limites por stack (estilo esx_inventoryhud)
- `Limits` em `data/grid.lua`: `enabled`, `ignoreWeight` (o peso deixa de bloquear e a interface esconde-o), `defaultLimit`, `itemLimits`.
- Por item: `limit = 100` em `data/items.lua` (prioridade: `limit` do item > `itemLimits` > `defaultLimit`; sem valor = sem limite).
- Com `limit = 100`, um slot guarda até 100. Ao adicionar mais (loja, craft, `AddItem`, ESX `addInventoryItem`) enche primeiro os stacks existentes e o resto vai para slots novos; se não houver espaço na grelha nada é adicionado.
- Ao arrastar para um stack, só passa o que cabe; stack cheio é recusado (`stack_full`). Stacks antigos acima do limite continuam a existir, mas não podem receber mais.
- Para voltar ao peso: `Limits.ignoreWeight = false` (e/ou `Limits.enabled = false`).

## Munições na arma + carregadores
- `Ammo` em `data/grid.lua`: `enabled`, `maxAmmo` (250), `allowLooseAmmo`, `loadTime`, `clips`.
- A arma guarda no metadata `ammo` (total, máx. `maxAmmo`; por arma podes pôr `maxAmmo` na definição) e `ammoInClip` (carregador atual). O slot mostra `carregador/total`.
- **Carregadores** são itens (`clip9`, `clip45`, `clip556`, `clip762`, `clip12`, `clip_sniper`, `clip22`, `clip38`, `clip44`, `clip50`; ver `data/items.lua`). Com a arma equipada, usar o carregador (clique/tecla do slot) mete as balas na arma. Serve para qualquer arma com o mesmo `ammoname`. O servidor valida arma equipada, compatibilidade, espaço (`maxAmmo`) e consome 1 carregador.
- O **R do jogo** recarrega o carregador a partir das balas guardadas na própria arma. Ao guardar a arma, o estado real (total + carregador) é gravado.
- Com `allowLooseAmmo = false` os itens `ammo-*` deixam de carregar armas e o botão "remover munição" desaparece. As lojas de exemplo passaram a vender carregadores.
- Para novos carregadores: acrescenta o item em `data/items.lua` e a entrada em `Ammo.clips` (nome → `{ ammo = 'ammo-9', rounds = 30 }`).
- Hook para outros scripts: `exports.ox_inventory:registerHook('loadClip', fn)`.

## Interface
- `UI` em `data/grid.lua`: `contextMenu` e `tooltip` estão **desligados** (sem menu do botão direito nem tooltip ao parar o rato). Põe `true` para os voltares a ter (o menu dá acesso a Dar/Largar, editar nota, copiar série e botões de itens).
- `weaponPanel`: com o rato sobre uma arma, **mantém o Alt pressionado** e aparece uma barra no topo do ecrã com as balas (carregador/total) e os componentes montados; clicar num componente remove-o. Ao largar o Alt a barra desaparece.
- Idioma: o inventário carrega o português por omissão (`setr inventory:locale "pt-br"` para mudar). Os nomes dos itens e armas vêm de `data/items.lua` e `data/weapons.lua` (editar `label` para traduzir).
- O botão "Organizar" foi removido da interface (`AutoSort.enabled = false`).
- Itens com `limit` mostram `quantidade/limite` (ex.: `10/100`).
- Tamanho dos slots: `--cell` no topo de `web/src/index.scss`.

## Extras
- **Organizar**: botão no cabeçalho de cada inventário (servidor calcula; cooldown em `AutoSort.cooldown`; não funciona com arma equipada).
- **Durabilidade**: `Durability.onZero = 'lock' | 'destroy' | 'none'` (`decay=true` no item continua a destruir; `durabilityEnd='keep'` protege).
- **Roupa**: `modules/clothing/client.lua`, adapter em `Clothing.adapter` (`default`, `illenium-appearance`, `fivem-appearance` ou `exports.ox_inventory:registerClothingAdapter`). Itens `clothing` alternam equipar/repor; `/outfits` guarda/aplica outfits (máx. `Clothing.maxOutfits`).
- **Consumíveis**: `client.status` continua a usar `esx_status` (hunger/thirst); som 3D opcional em `client.sound`.

## Instalação
1. **Backup da base de dados** (`ox_inventory`, `users.inventory`).
2. Substituir a pasta do recurso; em `web/` correr `bun install && bun run build` (ou npm/pnpm).
3. `ensure ox_inventory` depois de `ox_lib`, `oxmysql`, `es_extended`; `Config.CustomInventory = "ox"` no ESX.
4. Ajustar `data/grid.lua` e adicionar `size` aos itens.

## ESX
O `es_extended` grava o inventário com `getInventory(true)`, que descarta a rotação. Por isso a rotação é guardada em `xPlayer.metadata.oxRot` (`{slot = item}`), que o ESX já persiste em `users.metadata`; não é preciso alterar o es_extended. Ao carregar só é aplicada se o item no slot for o mesmo.

## Limitações conhecidas
- Hotbar: as teclas 1–5 usam os 5 primeiros itens ancorados na primeira linha (da esquerda para a direita); um item largo ocupa só uma tecla.
- Alterar a largura de uma grelha reposiciona itens (reparação automática de colisões).
- Sem containers aninhados; trocas não realocam automaticamente o item deslocado.
- Não foi possível executar o código neste ambiente: validação estática apenas. Faz o build e testa.

## Checklist de testes
- [ ] Mover item 1x1 / 2x3 / arma; colisão bloqueia e preview fica vermelho.
- [ ] R durante o arrasto e sobre um item parado; rotação persiste após fechar/abrir.
- [ ] Stack em cima de item igual; swap só se ambos couberem.
- [ ] Mover entre jogador ↔ stash/porta-luvas/mala/drop/contentor.
- [ ] Comprar numa loja para célula livre/ocupada/fora de limites; crafting.
- [ ] Mochila: abrir, colocar itens, peso (`Bags.weightContribution`), bloqueio de mochila dentro de mochila.
- [ ] Organizar (com e sem rotação, cooldown, arma equipada).
- [ ] Editar nota (limites, texto vazio, caracteres de controlo).
- [ ] Durabilidade a 0 (`lock`/`destroy`); consumíveis; roupa e `/outfits`.
- [ ] Tentativas maliciosas (slots inválidos, rot=2, duplo clique rápido, spam de swap) → rejeitadas sem dupe.
- [ ] Reiniciar recurso/servidor: inventários antigos migram sem perda.


## Crafting e XP

- O painel de craft ocupa exatamente o mesmo tamanho da grelha do jogador (colunas x linhas da config).
- Todos os inventários são 7x6 (`data/grid.lua`, `Grid.fixedSize = true` ignora o nº de slots pedido por scripts/stash).
- Receitas em `data/crafting.lua`: `level` (nível mínimo), `xp` (XP por craft), `skill` (por receita ou por bancada).
- Config em `Crafting` (`baseXp`, `exponent`, `maxLevel`, `defaultXp`). XP total do nível N = `baseXp * (N-1)^exponent`.
- Dados na tabela `ox_crafting_xp` (criada automaticamente). Exports: `GetCraftingXp`, `AddCraftingXp`, `SetCraftingXp` (identificador = `owner` do inventário, ex.: identifier ESX).
- Quick craft: não implementado.

## Atalhos (teclas 1-5)

- Painel vertical ao lado do inventário: arrasta um item da grelha para um atalho. O item **não sai** do inventário; o atalho é só uma referência (nome do item e, nas armas, o nº de série) que ocupa 1 slot.
- A tecla N usa sempre o item ligado ao atalho N, esteja onde estiver na grelha. Se o item acabar, o atalho fica apagado/vazio, sem deslocar os outros.
- Remover: duplo clique (ou botão direito) sobre o atalho. O mesmo item pode estar em vários atalhos. Guardado por personagem na tabela `ox_inventory_hotbar` (criada automaticamente).

## Menu de botões (`openMenu`)

Abre, no inventário secundário, uma lista de botões grandes (mesmo tamanho da grelha do jogador). Devolve o valor escolhido
(`nil` se o jogador fechar sem escolher) e pode executar código por opção. Usar dentro de uma thread (`CreateThread`).

```lua
local value = exports.ox_inventory:openMenu({
    id = 'policia_menu',               -- opcional
    label = 'Esquadra',
    options = {
        { label = 'Abrir cofre', value = 'cofre',
          onSelect = function() exports.ox_inventory:openInventory('stash', 'policia_cofre') end },
        { label = 'Roupeiro', description = 'Trocar de roupa', icon = '👕', value = 'roupa',
          event = 'meu_script:abrirRoupeiro' },                -- TriggerEvent (args = {...} opcional)
        { label = 'Serviço', value = 'servico', serverEvent = 'meu_script:toggleServico' },
        { label = 'Mais opções', menu = {                       -- submenu (botão "Voltar" automático)
            label = 'Extras',
            options = {
                { label = 'Algo sem inventário', value = 'x', onSelect = function() print('olá') end },
            },
        } },
        { label = 'Indisponível', disabled = true },
    },
})

print(value) -- 'cofre', 'roupa', ... ou nil
```

- Opções: `label`, `value` (por omissão o nº da opção), `description`, `icon` (emoji), `disabled`, `menu` (submenu), `onSelect(value, option)`,
  `event` / `serverEvent` (+ `args`).
- O inventário fecha-se ao escolher uma opção final, e só depois corre o código (por isso uma `onSelect` pode abrir outro menu, uma stash, etc.).
- `exports.ox_inventory:closeMenu()` fecha-o por código.

## Barra de roupa

- Coluna à direita do inventário com 13 peças (ícones SVG, animação ao tirar/pôr — `Clothing.animations`) (máscara, chapéu, camisola, calças, sapatos, colete, luvas, óculos, relógio, pulseira, colar, brincos, mochila). Clicar tira ou põe a peça.
- Ao tirar, a variação atual é guardada em memória e é reposta ao voltar a clicar. O estado (vestida / tirada / nada para repor) lê-se do ped.
- Valores "nus" assumem os modelos freemode (`mp_m/f_freemode_01`) — ajustar em `PIECES` (`modules/clothing/client.lua`) se usares outros.
- Desligar com `Clothing.enabled = false` em `data/grid.lua`.


## XP de job nos crafts

Além do XP pessoal (`ox_crafting_xp`), as receitas podem pedir/dar XP do **job** do jogador. O XP do job fica na tabela
`jobs`, coluna `metadata`, em JSON: `{"xp": {"Civis": 60}}` (a chave é o nome da skill). A tabela `jobs` e a coluna
`metadata` são criadas automaticamente ao iniciar o resource se não existirem.

Campos da receita (em `data/crafting.lua`; para limitar a bancada a certos jobs usa `groups = { kodaks = 0, ... }` na bancada):

| campo      | efeito |
|------------|--------|
| `level`    | nível pessoal mínimo (skill = `skill` da receita > `skill` da bancada > `Crafting.defaultSkill`) |
| `xp`       | XP pessoal ganho |
| `jobLevel` | nível mínimo do job atual do jogador |
| `jobXp`    | XP que o job ganha |
| `jobSkill` | skill do XP do job (por omissão igual à skill pessoal) |

O nível usa a mesma curva do XP pessoal (`Crafting.baseXp` / `exponent`). Exports (servidor):
`GetJobCraftingXp(job, skill)`, `AddJobCraftingXp(job, skill, amount)`, `SetJobCraftingXp(job, skill, xp)` e
`RefreshJobCraftingXp(job?)` (a leitura da base de dados é guardada 30 s; usa o refresh depois de editar à mão).
