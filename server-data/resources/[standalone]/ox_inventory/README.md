# ox_inventory (versão Grid)

Versão modificada do ox_inventory 2.47.9 para ESX, com inventário em grelha, sistema de craft com XP, atalhos por referência, barra de roupa e munições guardadas na arma. A API de slots do ox_inventory continua igual, por isso os scripts que já usam os exports normais não precisam de mudar.

Quase tudo se configura em `data/grid.lua`. O que não estiver lá usa os valores por omissão de `modules/grid/shared.lua`.

## Instalação

1. Faz backup da base de dados (principalmente `users.inventory` e `ox_inventory`).
2. Substitui a pasta do resource.
3. Dentro de `web/` corre `npm install` e `npm run build` (bun ou pnpm também servem). Sempre que mexeres em ficheiros de `web/src` tens de voltar a fazer o build.
4. No `server.cfg`, `ensure ox_inventory` depois de `ox_lib`, `oxmysql` e `es_extended`.
5. No `es_extended`, `Config.CustomInventory = "ox"`.

As tabelas novas (`ox_crafting_xp`, `ox_inventory_hotbar`, e a coluna `metadata` na tabela `jobs`) são criadas sozinhas quando o resource arranca. Não há SQL para correr à mão.

Se usas emojis nos labels dos jobs, a base de dados e a ligação do oxmysql têm de estar em `utf8mb4` (`?charset=utf8mb4` no fim da connection string).

## A grelha

Cada inventário é uma grelha de colunas x linhas, e cada item ocupa um retângulo dessa grelha. Por omissão todos os inventários são 7x6 (jogador, stashes, porta-luvas, mala, drops, lojas, tudo). Com `Grid.fixedSize = true` o número de slots que um script ou stash peça é ignorado e vale sempre o tamanho da config.

O tamanho de cada item resolve-se por esta ordem: `size` no `data/items.lua`, depois `Grid.itemSizes`, depois `weaponSize` para armas, e por fim `defaultSize` (1x1).

```lua
-- data/items.lua
['water']  = { label = 'Água', weight = 500, size = { 1, 2 } },
['lockpick'] = { label = 'Lockpick', weight = 160, size = { 1, 1 }, rotate = false },
```

Carregando em **R** com um item no cursor (ou parado debaixo do rato) o item roda 90 graus e passa de 2x1 para 1x2. Só o retângulo roda, a imagem do item fica sempre na mesma orientação. A rotação fica guardada. Com o ESX isso vai para `xPlayer.metadata.oxRot`, porque o `getInventory(true)` do es_extended deita fora essa informação; não é preciso mexer no es_extended.

O servidor valida todos os movimentos (colisões, limites, rotação, stacks, trocas, locks por slot). A interface só mostra o preview, que fica vermelho quando o item não cabe. Inventários antigos migram sozinhos ao carregar: o que colidir é recolocado e, se não couber, a grelha cresce em altura em vez de perder itens (`expandOnOverflow`).

O nome do item no slot ocupa duas linhas e encolhe o texto se ainda assim não couber, o que acontece muito com itens rodados.

## Limites por stack

Em vez de peso, cada slot guarda até X unidades de um item. Ligado com `Limits.enabled`, e com `Limits.ignoreWeight = true` o peso deixa de bloquear e a interface esconde-o.

```lua
-- data/items.lua
['bread'] = { label = 'Pão', weight = 100, limit = 100 },
```

A prioridade é `limit` do item, depois `Limits.itemLimits`, depois `Limits.defaultLimit`. Um item sem nenhum dos três não tem limite.

Com `limit = 100`, quando recebes 250 pães ficas com 100, 100 e 50 em slots diferentes. O `AddItem`, as lojas e o craft enchem primeiro os stacks que já existem e o resto vai para slots novos; se na grelha não couber tudo, não entra nada. No slot aparece `quantidade/limite`. Itens sem limite e armas brancas mostram só o número.

O `CanCarryItem` já conta com isto: calcula quantos stacks novos são precisos e vê se cabem de verdade na grelha, com as dimensões e a rotação dos itens.

## Mochilas e containers

Um item com `container = true` abre o seu próprio inventário.

```lua
['backpack'] = {
    label = 'Mochila', weight = 500, size = { 3, 3 }, stack = false,
    container = true, containerWidth = 6, containerHeight = 5, containerWeight = 20000,
    containerBlacklist = { 'backpack' },
},
```

Não é possível meter containers dentro de containers. `Bags.weightContribution` controla quanto do peso interno conta para o peso do jogador (1.0 é o comportamento original).

## Munições e carregadores

A arma guarda as balas dentro do próprio metadata: `ammo` é o total (incluindo o carregador) e `ammoInClip` o que está no carregador. O limite é `Ammo.maxAmmo` (250), ou `maxAmmo` na definição da arma se quiseres um valor diferente.

No inventário, no slot, na hotbar e no painel da arma aparece **carregador/reserva**. Uma arma com 100 no carregador e 150 de reserva mostra `100/150`.

As balas só entram na arma através de carregadores, que são itens normais. Com a arma na mão, usar o carregador mete as balas (com barra de progresso, tempo em `Ammo.loadTime`). O servidor confirma que a arma está equipada, que o carregador é compatível, que há espaço até ao máximo, e só depois consome 1 carregador. Se o limite for ultrapassado no meio da operação, o carregador é devolvido.

O R do jogo continua a recarregar normalmente a partir das balas guardadas na arma. O estado real (total e carregador) é enviado ao servidor sempre que fica estável, por isso o inventário reflete o que se passa no jogo, seja ao disparar, ao recarregar ou ao guardar a arma. Carregadores estendidos e drums funcionam: ao equipar, o código espera que o asset da arma carregue e só depois define o carregador, para não ficar preso ao tamanho base.

```lua
-- data/grid.lua
Ammo = {
    enabled = true,
    maxAmmo = 250,
    allowLooseAmmo = false,   -- false: itens ammo-* deixam de carregar armas
    loadTime = 1500,
    clips = {
        clip9  = { ammo = 'ammo-9',     rounds = 25 },
        clip556 = { ammo = 'ammo-rifle', rounds = 25 },
    },
}
```

Para criar um carregador novo, define o item em `data/items.lua` e acrescenta a entrada em `Ammo.clips`. O `ammo` tem de coincidir com o `ammoname` das armas que o vão usar. Para reagir a um carregador carregado há o hook `loadClip`:

```lua
exports.ox_inventory:registerHook('loadClip', function(payload)
    print(payload.source, payload.clip, payload.rounds)
end)
```

## Atalhos (hotbar)

São 5 atalhos, num painel à esquerda do inventário. Arrastas um item da grelha para um atalho e fica criada uma referência a esse item (o nome e, nas armas, o número de série). O item nunca sai do inventário nem ocupa lugar extra.

A tecla 1 a 5 usa sempre o item do atalho correspondente, esteja ele onde estiver. Se o item acabar, o atalho esvazia sem mexer nos outros. O mesmo item pode estar em vários atalhos. Para tirar, duplo clique no atalho. Ficam guardados por personagem na tabela `ox_inventory_hotbar`.

O painel que aparece no ecrã (Tab por omissão) é um toggle: carregas uma vez e fica, carregas outra e desaparece. Nas armas mostra as balas no carregador e a reserva.

## Craft

O painel de craft tem o mesmo tamanho da grelha do jogador. Escolhes a receita com as setas, vês os ingredientes que tens e os que faltam, e carregas em Craftar.

Como funciona o fluxo:

- Só se pode craftar se o resultado couber na grelha. Os ingredientes que são gastos por inteiro contam como espaço livre.
- Os ingredientes são gastos logo no início, antes da barra de progresso. Se cancelares a barra, não há reembolso.
- O item e o XP só são dados quando a barra termina.
- O inventário fecha durante o craft e não volta a abrir sozinho.

Ferramentas com durabilidade (`WEAPON_HAMMER = 0.05` nos ingredientes, por exemplo) gastam 5% da durabilidade em vez de desaparecer.

### Receitas e XP pessoal

```lua
-- data/crafting.lua
{
    name = 'debug_crafting',
    skill = 'crafting',                 -- skill da bancada (opcional)
    items = {
        {
            name = 'lockpick',
            ingredients = { scrapmetal = 5, WEAPON_HAMMER = 0.05 },
            duration = 5000,
            count = 2,                  -- ou { 1, 3 } para um valor aleatório
            level = 1,                  -- nível pessoal mínimo
            xp = 15,                    -- XP pessoal ganho
        },
    },
    points = { vec3(-1147.08, -2002.66, 13.18) },
    blip = { id = 566, colour = 31, scale = 0.8 },
}
```

O XP pessoal fica na tabela `ox_crafting_xp`, por identifier e por skill. O XP total para o nível N é `baseXp * (N - 1) ^ exponent`, e tudo isso se ajusta em `Crafting` (`baseXp`, `exponent`, `maxLevel`, `defaultXp`). Uma receita sem `xp` dá o `defaultXp`, a não ser que seja uma receita só de job.

### XP de job

O job pode ter o seu próprio XP, partilhado por todos os membros, guardado na coluna `metadata` da tabela `jobs`:

```json
{"xp": {"Civis": 60}}
```

A chave é o nome da skill. No `data/crafting.lua` usam-se estes campos:

| Campo | O que faz |
|-------|-----------|
| `jobLevel` | nível mínimo do job atual do jogador |
| `jobXp` | XP que o job ganha por craft |
| `jobSkill` | skill do XP do job (por omissão a mesma da skill pessoal) |

```lua
{
    name = 'debug_crafting_job',
    items = {
        {
            name = 'WEAPON_PISTOL_MK2',
            ingredients = { scrapmetal = 5 },
            duration = 5000,
            count = 1,
            jobLevel = 2,
            jobXp = 50,
            jobSkill = 'teste',
        },
    },
    points = { vec3(219.54, -868.24, 30.49) },
    groups = { families = 0, kodaks = 0, acres = 0, crips = 0, bloods = 0 },
}
```

Quem pode abrir a bancada decide-se com `groups`, como no ox_inventory normal. Uma receita que só tem `jobXp`/`jobLevel` (sem `xp` nem `level`) mostra só a barra do job e não dá XP pessoal. Quando a receita usa os dois, aparecem as duas barras.

A leitura do XP do job fica em cache durante 30 segundos. Se editares a tabela à mão, usa o `RefreshJobCraftingXp` ou espera.

### Exports de XP (servidor)

```lua
exports.ox_inventory:GetCraftingXp(identifier, 'crafting')      -- { level, xp, current, next, skill }
exports.ox_inventory:AddCraftingXp(identifier, 'crafting', 50)
exports.ox_inventory:SetCraftingXp(identifier, 'crafting', 0)

exports.ox_inventory:GetJobCraftingXp('kodaks', 'Civis')
exports.ox_inventory:AddJobCraftingXp('kodaks', 'Civis', 25)
exports.ox_inventory:SetJobCraftingXp('kodaks', 'Civis', 0)
exports.ox_inventory:RefreshJobCraftingXp('kodaks')             -- sem argumento limpa tudo
```

## Territórios

Zonas circulares onde os jobs disputam influência. As zonas (e só a disputa) ficam no seu próprio ficheiro, `data/influences.lua`; os crafts ligam-se a elas à parte, em `data/crafting.lua`:

```lua
zones = {
    {
        id = 'zona_norte',
        label = 'Zona Norte',
        coords = vec3(219.54, -868.24, 30.49),
        radius = 120.0,
        jobs = { 'kodaks', 'triade', 'families', 'civis' },
        minMembers = 3,      -- número, ou { default = 2, kodaks = 3 }
        tick = 5,            -- segundos entre cada atualização
        step = 1,            -- % por atualização
    },
}
```

Em `jobs` listas quem pode disputar a zona. A palavra `civis` junta todos os jobs que não são whitelisted (coluna `whitelisted` da tabela `jobs`) num único grupo, por isso dez desempregados e um lixeiro contam como 11 civis.

A regra, a cada `tick`:

- O grupo com **mais jogadores dentro da zona** é o dominante. Se houver empate no topo, ninguém sobe nem desce.
- Um grupo só conta se tiver pelo menos `minMembers` jogadores dentro. Abaixo disso a zona fica congelada.
- Se a zona não tem dono, o grupo dominante começa a subir a partir de 0%. Se o dominante já é o dono, a influência sobe até 100%.
- Se o dominante é outro grupo, a influência do dono desce `step` por tick. Ao chegar a 0% a zona fica neutra e, no tick seguinte, o novo grupo começa a subir. Por exemplo: kodaks a 100% e mais triades que kodaks lá dentro, desce até 1%, depois 0%, e só depois a triade começa a subir até 100%.

Quem pertence a um dos grupos da zona vê, ao entrar, uma caixa pequena no canto inferior direito com `Dominado: <job>` e `Progresso: <influência>%`. A borda tem a cor do dono (cinzento se a zona for neutra). O mapa mostra o raio e um blip por zona, com a cor do dono (`blipColours`). O estado fica guardado na tabela `ox_territories`, criada automaticamente, e é gravado ao fim de cada minuto e quando o resource pára.

Exports (servidor):

```lua
exports.ox_inventory:GetTerritory('zona_norte')                  -- { id, label, owner, influence, status, counts }
exports.ox_inventory:GetTerritories()
exports.ox_inventory:GetTerritoryInfluence('zona_norte', 'kodaks') -- % do job (0 se não for o dono)
exports.ox_inventory:GetPlayerTerritoryInfluence(source, 'zona_norte')
exports.ox_inventory:SetTerritory('zona_norte', 'kodaks', 50)    -- owner nil = neutra
```

Também é disparado o evento de servidor `ox_inventory:territoryOwnerChanged` (`zoneId, novoDono, donoAnterior`) sempre que uma zona muda de dono.

### Influência nos crafts

Uma receita (ou a bancada inteira) pode mudar de custo consoante a influência que o job do jogador tem numa zona. A ligação faz-se só no `data/crafting.lua`, com o `id` da zona definida em `data/influences.lua`; o ficheiro das influências não sabe nada de crafts. A influência do jogador é a da zona se o grupo dele for o dono, e 0 caso contrário. Os custos definem-se com listas de ingredientes normais, sem percentagens.

```lua
{
    name = 'WEAPON_PISTOL',
    ingredients = { scrapmetal = 10 },     -- custo sem influência
    duration = 5000,
    influence = {
        zone = 'zona_norte',
        access = 20,                       -- opcional: sem 20% de influência não deixa craftar
        tiers = {
            { from = 1,  ingredients = { scrapmetal = 5 } },                      -- tendo alguma influência
            { from = 50, ingredients = { scrapmetal = 2 }, duration = 3000 },     -- com 50% ou mais
        },
    },
}
```

Cada escalão substitui a lista de ingredientes (e, se tiver `duration`, o tempo da barra). Vale o escalão mais alto cujo `from` foi atingido; sem nenhum atingido usa os `ingredients` e a `duration` da receita. Para o caso mais simples, "com influência paga X, sem influência paga Y", basta um escalão com `from = 1`. Com `access` a receita só fica disponível a quem tiver essa influência. Se só quiseres exigir influência, sem custos diferentes, escreve `influence = 'zona_norte'` (equivale a `access = 1`).

O painel de craft mostra os ingredientes e o tempo do escalão atual e avisa quando falta influência. O servidor volta a validar tudo antes de gastar ingredientes.

### Craft contínuo

Com o rato em cima do botão Craftar, carregar em Enter faz crafts seguidos. Só pára quando cancelas a barra de progresso ou quando falta material, espaço, nível ou influência.

## Cabeçalho do jogador

Em vez do nome, o topo do inventário mostra o dinheiro do banco, o job e o grade: `💳 50,200 | Kodak's - Real G`. Se o grade for `boss`, acrescenta o dinheiro da sociedade (`| 💼 12,000`), lido do `esx_society`.

## Drops e interação

O drop aparece no mundo e, quando chegas perto, surge a ajuda do ESX a pedir E. Ao carregar abre-se o drop (o segundo inventário chama-se "Chão"). O F2 abre sempre o inventário do jogador, nunca um drop. Os crafts, lojas, stashes de evidências e licenças usam o mesmo sistema, com `ESX.ShowHelpNotification` (o ox_lib TextUI já não é usado em lado nenhum), e também se pode abrir o inventário normal estando perto de um deles.

## Barra de roupa

Uma coluna à direita do inventário com 13 peças: máscara, chapéu, camisola, calças, sapatos, colete, luvas, óculos, relógio, pulseira, colar, brincos e mochila. Carregar numa peça tira-a ou volta a pô-la, com uma animação própria, e a roupa só muda quando a animação acaba. Os cliques ficam bloqueados enquanto decorre.

Ao tirar, a peça que estava vestida é guardada em memória para ser reposta no clique seguinte. Os valores "sem roupa" assumem os modelos freemode (`mp_m_freemode_01` e `mp_f_freemode_01`); se usares outros, ajusta o `PIECES` em `modules/clothing/client.lua`. As animações podem desligar-se com `Clothing.animations = false` e a barra toda com `Clothing.enabled = false`.

Itens de roupa (`metadata.component` ou `metadata.prop`, mais `drawable` e `texture`) alternam entre equipar e repor. O comando `/outfits` guarda e aplica outfits por personagem, até `Clothing.maxOutfits`. O que lê e escreve a aparência vem de um adapter, escolhido em `Clothing.adapter`: `default`, `illenium-appearance`, `fivem-appearance` ou o teu, registado com `registerClothingAdapter`.

```lua
exports.ox_inventory:registerClothingAdapter('meu_sistema', {
    get = function() return exports.meu_sistema:getSkin() end,
    set = function(data) exports.meu_sistema:setSkin(data) end,
})
```

## Garagem (openGarage)

Lista de veículos no painel da direita: matrícula, nome, favorito, mudar o nome, retirar (ou pagar, no depósito) e, ao clicar num veículo, o estado (chassis, motor, combustível) e o que tem no porta-bagagens. Tem pesquisa e quatro ordenações (matrícula e nome, crescente e decrescente); os veículos que não estão na garagem ficam no fim e com o botão desativado.

O inventário só desenha a lista. Quem decide o que acontece é o teu script de garagens, que passa os veículos e as funções a chamar:

```lua
exports.ox_inventory:openGarage({
    label = 'Garagem Central',
    isPound = false,                 -- true: o botão passa a "Pagar"
    favorites = { },                 -- mesma estrutura de vehicles; aparecem primeiro
    vehicles = {
        {
            id = 12,                 -- o que volta nas funções (se faltar usa a matrícula)
            plate = 'ABC 123',
            label = 'Sultan RS',
            alias = 'Carro do trabalho',
            inGarage = true,
            model = `sultanrs`,
            body = 1000, engine = 850, fuel = 64,   -- chassis/motor 0-1000, combustível 0-100
        },
    },
    onSelect   = function(id) end,            -- Retirar / Pagar (fecha o inventário)
    onFavorite = function(id) end,            -- estrela
    onAlias    = function(id, alias) end,     -- nome novo (máx. 16 letras)
})
```

`openGarage` devolve o `id` escolhido, ou `nil` se o jogador fechar sem escolher. Depois de favoritar ou mudar o nome, manda a lista nova sem fechar:

```lua
exports.ox_inventory:updateGarage({ vehicles = novaLista, favorites = novosFavoritos })
```

Também aceita o formato do evento `ox_inventory:garage(elements, favorites, title, isPound, onSelect, onFavorite, onAlias)` e `ox_inventory:updateGarage(elements, favorites, isPound)`, onde cada veículo tem `value.plate`, `value.vehicle.{model, bodyHealth, engineHealth, fuel}`, `alias`, `label` e `inGarage`.

O porta-bagagens vem da base de dados (ou do inventário já carregado) pela matrícula, por isso mostra o que está mesmo guardado. Não lhe mexe: é só pré-visualização, no máximo 60 itens.

### Garagens incluídas (data/garages.lua)

O zgarage está dentro do inventário, por isso já não é preciso o resource à parte (tira-o do `server.cfg`). Os pontos são os mesmos: `Garages`, `Impounded` e `orgs` em `data/garages.lua`.

- **Garagem pessoal:** `E` no ponto de abrir mostra os veículos do jogador guardados nessa garagem (`stored = 1`, do `type` configurado). Retirar põe-no a `stored = 2` e faz aparecer o veículo na vaga. Para guardar, entra com o veículo no ponto vermelho e carrega em `E`.
- **Depósito:** lista os veículos fora da garagem (`stored` 0 ou 2) que não estejam no mapa. O botão diz "Pagar"; com `poundPrice` acima de 0 cobra esse valor (dinheiro em mão e, se não chegar, banco).
- **Organizações:** só quem tem o job do ponto o vê. Mostra todos os veículos do job; os que estão fora aparecem com o botão desativado.
- **Favoritos e nomes:** ficam na tabela `ox_garage_vehicles`, criada sozinha. Nas garagens pessoais são de cada jogador; nas de organização são partilhados por todo o job.

O servidor confirma tudo antes de mexer na base de dados: se o veículo é do jogador (ou do job), o estado em que está e se o jogador está perto do ponto. Guardar só funciona com um veículo que seja teu (ou do teu job).

Precisa das colunas `plate`, `owner`, `vehicle`, `stored`, `type` e `job` em `owned_vehicles`, as mesmas que o zgarage já usava.

## Menu de botões (openMenu)

Mostra uma lista de botões no inventário secundário. Devolve o valor da opção escolhida (ou `nil` se o jogador fechar), e cada opção pode executar código, abrir um submenu ou disparar um evento. Tem de ser chamado dentro de uma thread, porque espera pela escolha.

```lua
CreateThread(function()
    local escolha = exports.ox_inventory:openMenu({
        label = 'Esquadra',
        options = {
            { label = 'Abrir cofre', value = 'cofre',
              onSelect = function() exports.ox_inventory:openInventory('stash', 'policia_cofre') end },
            { label = 'Roupeiro', description = 'Trocar de roupa', value = 'roupa',
              event = 'meu_script:abrirRoupeiro' },
            { label = 'Entrar de serviço', value = 'servico', serverEvent = 'meu_script:servico' },
            { label = 'Mais', menu = {
                label = 'Extras',
                options = { { label = 'Qualquer coisa', value = 'x', onSelect = function() print('olá') end } },
            } },
            { label = 'Indisponível', disabled = true },
        },
    })

    print(escolha)
end)
```

Campos de cada opção: `label`, `value` (por omissão o número da opção), `description`, `icon`, `disabled`, `menu` (submenu, com botão de voltar automático), `onSelect(value, option)`, `event` / `serverEvent`, `args`, `readOnly` (só para ler) e `keepOpen` (o painel fica aberto porque a seguir se mostra outro menu). O menu aceita `clear = true`: sem desfoque nem o inventário ao lado. O inventário fecha quando se escolhe uma opção final e só depois corre o código, por isso a `onSelect` pode abrir uma stash ou outro menu sem problemas. `exports.ox_inventory:closeMenu()` fecha o menu por código.

## Outras opções

**Durabilidade.** `Durability.onZero` define o que acontece quando chega a 0: `'lock'` (o item fica inutilizável até ser reparado), `'destroy'` ou `'none'`. Itens com `decay = true` continuam a ser destruídos, e `durabilityEnd = 'keep'` protege um item.

**Interface.** O menu de contexto e o tooltip estão desligados (`UI.contextMenu`, `UI.tooltip`). Com o rato sobre uma arma, manter Alt mostra no topo do ecrã as balas e os componentes montados, e clicar num componente remove-o (`UI.weaponPanel`).

**Idioma.** Português por omissão. Para mudar: `setr inventory:locale "pt-br"` ou `"en"`.

**Aspeto.** O tamanho das células é a variável `--cell` no topo de `web/src/index.scss`. A cor do fundo do ecrã está em `.inventory-wrapper` no mesmo ficheiro.

**Organizar.** A lógica existe mas o botão foi removido (`AutoSort.enabled = false`).

**Consumíveis.** Continuam a usar o `esx_status` (fome e sede).

## Estado e limitações

Tudo foi desenvolvido e validado por leitura do código, sem correr num servidor FiveM, por isso convém testar cada parte antes de pôr em produção. Os pontos mais sensíveis são as animações da barra de roupa (os clips são os base do GTA e as fases podem precisar de ajuste), a sincronização das balas com carregadores estendidos, e o dinheiro da sociedade no cabeçalho, que depende do callback do `esx_society`.

Alterar a largura de uma grelha já em uso reposiciona itens. Não há containers dentro de containers, e trocar dois itens não realoca automaticamente o que foi deslocado.

## Banco (data/banks.lua)

Banco no inventário (estilo gbank): carregar **E** num ATM (props do mapa) ou num balcão abre o painel no lado direito.

- **Contas**: pessoal (conta `bank` do ESX), da empresa (`society_<job>` do esx_addonaccount, só cargos em `businessRanks`) e partilhadas (um jogador dá acesso à sua conta a outro, por ID; o dono tem de estar online).
- **Operações**: depositar, levantar (precisa de espaço na grelha para o item `money`), transferir por ID de jogador online (com descrição), tudo registado em *Movimentos*.
- **Tabelas** (criadas sozinhas): `ox_bank_transactions` e `ox_bank_access`.
- **Segurança**: o servidor valida sessão e distância ao ponto de abertura, saldo, espaço, acesso às contas partilhadas e impede operações em simultâneo. Os props de ATM não são sincronizados: com `strictATM = true` só abre nas coordenadas de `atmCoords`.
- **Export**: `exports.ox_inventory:openBank({ state = ..., label = ... })` (o estado vem do callback `ox_inventory:bank:open`).
- Coordenadas dos bancos em `data/banks.lua` são exemplos: confirma-as no teu mapa. Depois de atualizar corre `npm run build` em `web/`.

## Marketplace (data/market.lua)

Marketplace no inventário: nos pontos do mapa (marcador + **E**) abre um painel com três separadores.

- **Comprar**: pesquisa e filtros (tudo, armas, outros). Mostra o preço por unidade (e o total). Clica num anúncio, escolhe a quantidade (ou *Máx*) e *Comprar*; o valor sai do banco e o anúncio fica com o que sobrar. Armas e itens sem stack compram-se inteiros.
- **Vender**: escolhe um item do inventário, define a quantidade (um anúncio pode ter um stack grande) e o **preço por unidade**; vês o total e quanto recebes depois da taxa (`fee`, 5% por defeito). Armas e itens que não se juntam num slot vão um a um, com preço do item. O item sai do inventário e o metadata (série, balas, durabilidade) é preservado.
- **Meus**: os teus anúncios (cancelar devolve o item; os expirados também) e os ganhos por recolher, que vão para o banco.
- **Segurança**: o servidor confirma o item no slot, o limite de anúncios, o saldo e o espaço, e a compra é atómica (dois jogadores não compram o mesmo anúncio). Itens em `blockedItems` não se vendem.
- **Tabelas** (criadas sozinhas): `ox_market_listings` e `ox_market_earnings`. Pontos em `data/market.lua` são exemplos: confirma as coordenadas. Depois de atualizar corre `npm run build` em `web/`.

## Pesquisa e ordenação nos armazéns

Todos os inventários de armazenamento (stashes, porta-malas, porta-luvas, contentores…; não nos drops) têm por cima da grelha uma caixa de pesquisa. A pesquisa ignora acentos e maiúsculas, aceita vários termos separados por `;` e esbate os itens que não coincidem. Textos: `ui_storage_search` e `ui_storage_sort`.

## Organizações (data/orgs.lua)

Cada org tem um marcador no seu local (só visível para quem tem o job). Com **E** abre-se o menu de ações **no próprio inventário** (painel de seleção, sem `esx_menu_default`): Baú, Roupa e, para o `boss`, Gestão (`esx_society:openBossMenu`) e Baú da Chefia.
- Os baús (`<job>` e `<job>_chefes`) são registados pelo servidor a partir do config (já não é preciso o evento `ox:loadStashes`). O da chefia só abre ao grau `boss`.
- Roupa: `clothes = 'inventory'` usa os outfits guardados do inventário (`/outfits`); `'dressing'` mantém o guarda-roupa ESX (`zcore:orgs:getPlayerDressing/getPlayerOutfit`).
- Se mantiveres o script antigo (`cl_orgs.lua`), desativa-o para não teres dois marcadores. O menu F6 (revistar, algemar…) não foi migrado.
