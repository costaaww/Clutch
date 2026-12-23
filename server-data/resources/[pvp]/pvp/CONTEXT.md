# Clutch PVP — contexto completo do servidor (para IA)

Este documento descreve tudo o que é preciso saber sobre o servidor **Clutch PVP** para trabalhar no código sem o ler todo primeiro. Está escrito a partir do código real (dezembro de 2026). Quando houver dúvida entre este texto e o código, **o código manda**.

---

## 1. O que é

**Clutch PVP** é um servidor **FiveM (GTA V)** de PvP competitivo, inspirado em **Valorant**, **CS2** e **Fortnite**:

- Lobby 3D com o grupo, separadores e loja ao estilo Valorant/Fortnite.
- Partidas por rondas (atacantes contra defensores) com fase de compra, economia, troca de lados ao intervalo e prolongamento.
- Matchmaking por MMR, ranks (sem divisões) e temporadas.
- Cosméticos: skins de armas (modelos 3D com efeitos), editor de personagem, loja diária, pacotes mensais e passe de batalha.
- Social: grupos de até 5, convites, lista de amigos, bloqueios, chat e voz de grupo, reports para o Discord.

Não há roleplay, economia "real" do ESX, veículos nem mundo aberto. O jogador entra, vai direto para o lobby e só sai do lobby para jogar partidas.

O dono do projeto escreve em **português europeu**. As respostas, comentários de código e textos do jogo são em **pt-PT**, com tradução para inglês.

---

## 2. Regras do projeto (obrigatórias)

Estas regras foram pedidas pelo dono e valem para qualquer alteração:

1. **Um único resource: `pvp`.** Nada de resources ou scripts independentes novos. Tudo vive em `server-data/resources/[pvp]/pvp/`.
2. **O servidor é autoritário.** Todas as operações importantes são validadas no servidor. Nunca confiar só no client. A NUI só envia *intenções*; o servidor decide e responde.
3. **O client nunca adiciona Coins.** Coins só mudam no servidor: compras, recompensas, comandos de admin, reembolsos e, no futuro, Tebex.
4. **Não inventar exports nem funções de bibliotecas.** Verificar sempre que existem antes de usar (ESX, ox_lib, oxmysql, pma-voice, esx_skin). Os componentes de armas, por exemplo, foram confirmados em `es_extended/shared/config/weapons.lua`.
5. **Não criar opções falsas.** Cada definição na NUI tem de ter efeito real no jogo.
6. **Código completo e funcional.** Sem pseudocódigo.
7. **Segurança:**
   - `server.cfg` tem a `sv_licenseKey` em texto simples. Nunca a mostrar, copiar ou enviar. Ler só linhas específicas (`ensure`, `add_ace`, voz).
   - O mesmo vale para `sv_tebexSecret`.
   - O webhook do Discord vem do convar **`set pvp_reports_webhook "..."`**. Tem de ser `set`, não `setr`, para nunca chegar aos clients. Nunca o pôr no código, pedir ou imprimir.
   - Nunca enviar o `identifier` do ESX para a NUI. A NUI só vê o **ID fixo (`pid`)** e o nome.
   - Não pôr dados pessoais do dono (nome, email, identificadores) em pedidos externos.
8. **Estilo de trabalho (modo "ponytail").** Fazer a alteração mais pequena que resolva o pedido por completo. Reutilizar o que já existe. Lógica nova não trivial deixa um `assert` de autoverificação. No fim de cada resposta, 1–2 linhas sobre o que ficou por fazer e os riscos.

---

## 3. Stack e dependências

| Peça | Uso |
|---|---|
| **FiveM**, `fx_version 'cerulean'`, `lua54 'yes'` | Plataforma. Lua 5.4 (CfxLua): inteiros, `math.tointeger`, `//`, `&`, `>>`, `utf8`. |
| **ESX Legacy** (`es_extended`) | Identidade do jogador (`xPlayer.identifier`), evento `esx:playerLoaded`, `ESX.GetExtendedPlayers()`. Não se usa o dinheiro nem os jobs do ESX. |
| **esx_skin + skinchanger** | Aparência do personagem. O pvp grava com o export `exports.esx_skin:SaveSkin(src, skin, cb)` e lê `users.skin` diretamente. O editor do esx_skin **não** é usado (precisa de esx_identity/multicharacter, que não existem). |
| **ox_lib** | `lib.callback.register` / `lib.callback.await` (toda a comunicação client↔servidor de pedidos), `lib.progressBar` (consumíveis), `lib.notify`. |
| **oxmysql** | `MySQL.query/scalar/single/prepare/insert/update/transaction`, todas com `.await`. Também `MySQL.ready`. |
| **pma-voice** | Voz de grupo: export de servidor `exports['pma-voice']:setPlayerCall(src, canal)`. O servidor verifica `GetResourceState('pma-voice') == 'started'`. |
| **React 18 + TypeScript + Vite** | NUI em `web/`. `npm run build` corre `tsc && vite build` e gera `web/dist`. |
| **MySQL 8 / MariaDB 10.5+** | Base de dados do ESX, com tabelas `pvp_*`. |

Resources instalados:

- `[core]`: esx_lib, esx_loadingscreen, esx_notify, esx_skin, es_extended, skinchanger.
- `[standalone]`: oxmysql, ox_lib, pma-voice, **bob74_ipl** (carrega os interiores e IPL do GTA; sem ele faltam em todo o mapa. Tinha sido tirado a 16/12 e voltou a 23/12: não tirar).
- Removidos por não serem usados (guardados em `D:\pvp\backup\resources-removidos`): cfxlua-require, esx_context, esx_progressbar, esx_textui.
- `[pvp]`: `pvp`.
- `resources/skinforge` existe mas **não é iniciado**. Serve só de fonte de modelos e ícones das skins (ver §13).

Ordem no `server.cfg`: `ensure chat`, `oxmysql`, `esx_lib`, `es_extended`, `[core]`, `[standalone]`, `pvp`. `sv_maxclients 48`. Convars de voz: `voice_useNativeAudio true`, `voice_useSendingRangeOnly true`, `voice_enableUi 0`, `voice_enableRadioAnim 1`. Os admins são `group.admin`, que tem `command allow`; os comandos do pvp são restritos e por isso só admins e consola os podem usar.

---

## 4. Estrutura de ficheiros

```
pvp/
├─ fxmanifest.lua            ordem dos scripts, ui_page, stream, dependências
├─ CONTEXT.md                este documento
├─ sql/install.sql           estrutura completa da BD (as tabelas novas também são criadas por DB.Migrate)
├─ shared/                   carregado no servidor E no client, por esta ordem:
│  ├─ config.lua             Config.* — modos, matchmaking, veto, economia, jogo, itens, vestuário, definições,
│  │                         desafios, passe, reports, amigos, grupo, lobby, textos (Config.Text)
│  ├─ lang.lua               idiomas: Lang.List, Lang.en (dicionário "texto pt" → "texto en"), Lang.T
│  ├─ ranks.lua              Ranks: MMR → rank (sem divisões), pontos de vitória/derrota e bónus de desempenho
│  ├─ utils.lua              Utils.Ratio, Utils.Truncate (UTF-8), Utils.Throttle (só servidor)
│  ├─ maps.lua               Maps: lista de mapas (zona e spawns)
│  ├─ weapons.lua            Weapons: armas das partidas, preços, categorias, pistola grátis, faca
│  ├─ weaponskins.lua        SkinThemes e SkinGuns: dados das skins (modelos, efeitos, peças que rodam)
│  ├─ loadout.lua            Loadout: níveis de arma, XP, acessórios por arma
│  └─ shop.lua               Shop: catálogo de skins (preço por raridade), pacotes, skins exclusivas do passe
├─ server/
│  ├─ database.lua           DB.*: migrações e todas as consultas partilhadas
│  ├─ main.lua               PVP.*: registo de jogadores, perfil, nome, ciclo de vida, arranque
│  ├─ party.lua              Party.*: grupos, convites, expulsar, sair, promover, voz e chat de grupo
│  ├─ matchmaker.lua         Matchmaker.Find: algoritmo puro de emparelhamento
│  ├─ matchmaking.lua        Matchmaking.*: filas por modo, iniciar/cancelar procura
│  ├─ matches.lua            Matches.*: partida criada, sorteio, banimento de mapas, passagem ao jogo
│  ├─ game.lua               Game.*: rondas, economia, compras, mortes, validação de tiros, resultado
│  ├─ ranking.lua            Ranking: classificação geral (top 100 em cache)
│  ├─ settings.lua           Settings.Sanitize + gravar definições
│  ├─ shop.lua               Coins.Add, loja diária, pacote do mês, compra, comandos de admin, reembolso das pinturas
│  ├─ wardrobe.lua           skins de armas (ver/equipar), state bag pvpSkins, gravar aparência
│  ├─ loadout.lua            XP de arma, acessórios, comando pvp_setweaponlevel
│  ├─ reports.lua            Reports: webhook do Discord (reports e alertas anti-batota)
│  ├─ playtime.lua           Playtime: tempo de jogo (pvp_players.playtime), gravado a cada 5 min e ao sair
│  ├─ discord_bot.js         bot do Discord (JS, Node 22): gateway + comando /playtime
│  ├─ seasons.lua            Seasons: temporada ativa, mudança de temporada, comando pvp_newseason
│  ├─ progression.lua        Progression: desafios diários/semanais e passe de batalha
│  └─ friends.lua            Friends: amigos, pedidos, bloqueios
├─ client/
│  ├─ appearance.lua         aplica skins do esx_skin a qualquer PED (os do lobby)
│  ├─ lobby.lua              cena 3D do lobby: câmaras, PEDs do grupo, editor, clone da arma
│  ├─ main.lua               PVP.SendUI / PVP.Forward / PVP.T, abrir/fechar lobby, notificações
│  ├─ party.lua              eventos do grupo + reencaminhamento de grupo, amigos, passe, report, desafios
│  ├─ matchmaking.lua        mm:start / mm:cancel / ranking:get + contadores
│  ├─ matches.lua            fase de banimento
│  ├─ game.lua               jogo no client: spawn, zona, morte, espectador, consumíveis, HUD, teclas
│  ├─ settings.lua           gravar definições, pré-ouvir som de kill
│  ├─ shop.lua               shop:get / shop:buy + saldo
│  ├─ wardrobe.lua           editor de personagem, equipar skins, clone 3D da arma, loadout
│  └─ weaponskins.lua        desenha as skins por cima das armas (adaptado do pack Skinforge)
├─ stream/                   93 ficheiros: modelos .ydr das skins (w_vg_*), texturas vgt_*.ytd; stream/attach: acessórios do tema (w_vg_at_*),
│                            peças que rodam w_vg_p_*.ydr, skinforge.ytyp
└─ web/                      NUI (React)
   ├─ src/App.tsx            raiz: estado global, eventos NUI, separadores, modais
   ├─ src/types.ts           tipos de todos os dados vindos do Lua
   ├─ src/i18n.ts            t('texto pt') + dicionário en
   ├─ src/mock.ts            dados falsos para desenvolver no browser
   ├─ src/hooks/             useNui (fetchNui, useNuiEvent, isBrowser), useToasts, useNow
   ├─ src/pages/             PlayPage, LoadoutPage, PassPage, WardrobePage, ShopPage, SettingsPage, RankingPage
   ├─ src/components/        TopBar, FriendsPanel, InviteModal, InviteStack, PartyPanel, PartyChat,
   │                         DailyChallenges, VetoScreen, GameHud, BuyMenu, ResultScreen, ReportModal,
   │                         NamePrompt, Nameplates, RankBadge, WeaponStage, Toasts, Logo, Icons, Status
   ├─ src/styles/global.css  todo o CSS
   └─ public/                skins/icons (*.webp), skins/fx (vídeos dos efeitos), weapons/gta (ícones das armas)
```

Ordem do manifesto: `@ox_lib/init.lua`, `@es_extended/imports.lua`, depois os shared pela ordem acima. No servidor vem primeiro `@oxmysql/lib/MySQL.lua`, depois os ficheiros pela ordem da árvore. A ordem importa porque os módulos são globais (`PVP`, `Party`, `Game`, …) e alguns usam outros no carregamento (asserts).

`ui_page 'web/dist/index.html'`. `files` inclui `web/dist/**/*` e `stream/skinforge.ytyp`. `data_file 'DLC_ITYP_REQUEST' 'stream/skinforge.ytyp'` regista os modelos das skins.

---

## 5. Identidade do jogador e ciclo de vida

### IDs

- **`identifier`** (ESX, ex.: `char1:...`): chave de todas as tabelas. **Nunca** vai para a NUI.
- **`pid`** ("ID fixo"): número permanente por ordem de chegada (`pvp_players.pid`, AUTO_INCREMENT). É o ID que os jogadores veem, usam para adicionar amigos, convidar e reportar, e que os **comandos de staff** recebem. `PVP.SourceFromPid(pid)` converte-o no `source` de um jogador ligado.
- **`source`** (id de servidor FiveM): muda a cada ligação. Usado internamente e nas payloads de grupo e partida (`id`).
- **Nome:** escolhido uma única vez na primeira entrada (`pvp_players.nickname`, único, 3–16 caracteres `[A-Za-z0-9_]`). Até escolher, aparece como `Jogador #<pid>`. O nome do FiveM só fica gravado em `pvp_players.name` e nunca é mostrado. Sem nome não se pode procurar partida (`T.NameRequired`).

### Carregamento (`server/main.lua`)

1. `onResourceStart` → `DB.Migrate()` → `Seasons.Load()` → `PVP.dbReady = true` → carrega quem já está ligado. Isto permite `restart pvp` com jogadores dentro.
2. `esx:playerLoaded` → `loadPlayer`:
   - `DB.LoadPlayer` cria ou atualiza a conta, as stats e a linha de ranking da temporada.
   - Constrói `PVP.Players[src]` com `identifier, pid, name, named, status, coins, mmr, peakMmr, wins, losses, bestStreak, kills, deaths, assists, matches, settings, inventory, equipped, skin, skinRev, weaponXp, attachments, weaponStats`.
   - Garante uma aparência por defeito (`{ sex = 0 }`) através do esx_skin.
   - Põe o jogador no routing bucket **`Config.Lobby.BucketOffset + src`** (1000 + src). Cada jogador fica sozinho no lobby e sem população.
   - Partilha as skins equipadas (`PVP.ShareSkins`), cria o grupo de 1 (`Party.OnPlayerLoaded`) e envia `pvp:client:ready`.
3. `playerDropped`, por esta ordem: `Matchmaking.OnPlayerDropped` → `Matches.OnPlayerDropped` → `Game.OnPlayerDropped` → `Party.OnPlayerDropped` → apaga `PVP.Players[src]` e os throttles.

### Estado do jogador

`PVP.Status`: `available` | `searching` | `in_match`. A maior parte das ações (convites, sair do grupo, editar personagem, procurar partida) exige `available`.

### Client

- `client/main.lua` abre o lobby sozinho depois do spawn do ESX (`pvp:client:ready`) e no fim de cada partida.
- **O jogador não consegue fechar o lobby.** Só fecha quando a partida começa (`PVP.CloseLobby` em `pvp:game:start`).
- O minimapa fica sempre escondido (`DisplayRadar(false)` em ciclo). O HUD é todo da NUI.

---

**Avatar do Discord** (`PVP.FetchAvatar` em `server/main.lua`): ao entrar, o servidor pede o utilizador à API do Discord com o token do bot (convar só do servidor `discord:botToken`) e grava o URL validado (`PVP.AvatarUrl`, só `cdn.discordapp.com`) em `pvp_players.avatar`. Vai com o grupo, banimento de mapas, tabela da partida/resultado, amigos e ranking (campo `avatar`). Sem token ou sem Discord ligado ao FiveM: fica o último gravado ou a inicial do nome (`web/src/components/Avatar.tsx`). O URL contém o ID do Discord do jogador.

**Tempo de jogo e /playtime no Discord**: `server/playtime.lua` conta os segundos com a conta carregada (de `loadPlayer` a `playerDropped`) e soma-os em `pvp_players.playtime` a cada 5 min, ao sair e no stop do resource (se o servidor cair perde-se no máximo 5 min). `server/discord_bot.js` liga o bot da whitelist (`discord:botToken`) ao gateway do Discord e regista no servidor `discord:guildId` o comando `/playtime` (só esse comando, por POST: os outros da aplicação ficam). Uso: `/playtime` (top 10), `/playtime utilizador:@membro`, `/playtime jogador:#123 | nome | ID do Discord | top`. Aberto a todos (só lê). Os ligados contam com o tempo ainda não gravado (export `playtimeLive`) e aparecem com 🟢. Desligar: `set pvp_discord_comandos 0`.

## 6. Comunicação client ↔ servidor ↔ NUI

### Padrão de pedido (ações do jogador)

```
NUI  fetchNui('party:invite', { pid })            (web/src/hooks/useNui.ts)
  → Lua client  PVP.Forward('party:invite', 'pvp:party:invite')
      RegisterNUICallback → lib.callback.await(servidor) → PVP.Localize(res) → cb(res)
  → Servidor  lib.callback.register('pvp:party:invite', function(src, data) ... return { ok, error?, message?, ... } end)
```

- Todas as respostas seguem `{ ok = true|false, error = 'texto pt', message = 'texto pt', ...dados }`.
- `PVP.Localize` traduz `error` e `message` para o idioma do jogador (`Lang.T`).
- Na NUI, `run(event, data)` (em `App.tsx`) chama `fetchNui` e mostra um toast vermelho com o erro ou verde com a mensagem.
- No browser (`isBrowser`), `mockRun` e `loadMock` em `mock.ts` simulam o servidor.

### Push do servidor

- O servidor envia `TriggerClientEvent('pvp:...')` ao client.
- O client reenvia à NUI com `PVP.SendUI(action, data)`, que é um `SendNUIMessage({ action, data })`.
- A NUI recebe com `useNuiEvent(action, handler)`.

### Regras práticas

- Lua envia `{}` para arrays vazias, por isso a NUI usa `Array.isArray(x) ? x : []`.
- Tempos chegam relativos (`timeLeft`, `elapsed`, `endsIn` em segundos) e a NUI converte-os para instantes absolutos.
- `Utils.Throttle(src, key, ms)` limita a frequência em quase todos os callbacks (anti-spam). Devolve `T.TooFast`.
- Validar sempre o tipo de `data` (`type(data) == 'table'`, `math.tointeger(tonumber(x))`, listas conhecidas).

### Lista de callbacks do servidor (`lib.callback`)

| Callback | Ficheiro | O que faz |
|---|---|---|
| `pvp:getLobbyData` | main | perfil, grupo, contadores, partida, definições, equipados |
| `pvp:profile:setName` | main | escolher nome (uma vez) |
| `pvp:party:invite/respond/kick/leave/promote/voice/chat` | party | grupo |
| `pvp:mm:start`, `pvp:mm:cancel` | matchmaking | procura de partida |
| `pvp:match:ban` | matches | banir mapa |
| `pvp:game:buy`, `pvp:game:sell`, `pvp:game:use` | game | compra/venda na fase de compra, usar consumível |
| `pvp:ranking:get` | ranking | top 100 + linha própria + temporada |
| `pvp:settings:save` | settings | gravar definições |
| `pvp:shop:get`, `pvp:shop:buy` | shop | loja |
| `pvp:wardrobe:get`, `pvp:wardrobe:equip`, `pvp:wardrobe:saveSkin` | wardrobe | skins de armas e aparência |
| `pvp:loadout:get`, `pvp:loadout:attach` | loadout | níveis e acessórios |
| `pvp:report` | reports | report de jogador |
| `pvp:challenges:get` | progression | desafios diários (painel do Jogar) |
| `pvp:pass:get`, `pvp:pass:claim`, `pvp:pass:buy` | progression | passe de batalha |
| `pvp:friends:get/add/respond/remove/block/unblock` | friends | amigos e bloqueios |

### Eventos servidor → client

`pvp:client:ready`, `pvp:notify(kind, text)`, `pvp:coins(n)`, `pvp:party:update`, `pvp:party:invited`, `pvp:party:chat`, `pvp:mm:counts`, `pvp:match:update`, `pvp:match:ended`, `pvp:game:start`, `pvp:game:spawn`, `pvp:game:state`, `pvp:game:kill`, `pvp:game:result`, `pvp:friends:changed`.

### Evento client → servidor

Só um: `pvp:game:died(killerId, weaponHash, headshot, assisters)`. É validado no servidor (ver §9).

### Callbacks NUI locais (sem servidor)

`ui:ready`, `lobby:focus`, `game:buyClose`, `settings:preview`, `wardrobe:preview/editor/camera/turn/weaponPreview/weaponRotate`. `wardrobe:equip` e `settings:save` passam pelo client antes de irem ao servidor.

---

## 7. Lobby (cena 3D e NUI)

### Cena

- Topo da Maze Bank Tower: `Config.Lobby.Origin = vec4(-75.0, -818.5, 326.18, 160.0)`. Hora 21, tempo `CLEAR`.
- **PEDs locais, não networked**, um por membro do grupo, em `Config.Lobby.Slots`. O jogador local fica sempre no centro. Cada PED tem uma animação de `Config.Lobby.Animations` e a aparência é lida do servidor (`members[].skin`, com `skinRev` para saber quando mudou).
- Clicar no nome de um membro foca a câmara nele (`lobby:focus`, `FocusCamera`).
- **Editor de personagem:** o próprio PED fica de pé sem animação. Há câmaras por zona (`EditCameras`: corpo, cara, tronco, pernas, pés), A/D rodam o boneco, e um fundo próprio (parede e chão na cor dos menus).
- **Clone 3D da arma** (Loadout e Loja): câmara própria bem acima do lobby. Pode rodar-se arrastando com o rato e mostra a skin e os acessórios escolhidos.

### Barra de topo (`TopBar.tsx`)

Separadores: **Jogar**, **Loadout**, **Passe**, **Vestuário**, **Loja**, **Definições**, **Ranking**. À direita estão as Coins, o botão de **amigos** (ícone de pessoas) e o cartão de perfil com nome, ID e rank.

### Separadores

- **Jogar (`PlayPage`):**
  - Painel do grupo.
  - Chat de grupo no canto inferior esquerdo (`PartyChat`).
  - Botão de convidar, que abre o `InviteModal` com os **amigos online** e um campo para convidar por ID fixo.
  - Seletor de modo **por cima** do botão JOGAR, com contadores de jogadores em procura por modo.
  - Painel de **desafios diários** no canto superior direito (`DailyChallenges`, callback `pvp:challenges:get`).
  - A cena 3D fica visível neste separador e no Vestuário (`SCENE_TABS`); os outros cobrem o ecrã.
- **Loadout (`LoadoutPage`):** todas as armas por secção (pistolas, principais, corpo a corpo), com nível, barra de XP e estatísticas por arma (kills, headshots, acertos). Dentro de cada arma:
  - Acessórios por slot, bloqueados até ao nível da arma.
  - **Todas** as skins dessa arma: as compradas primeiro, as outras com cadeado. Uma skin bloqueada pode ser vista no clone 3D mas não equipada ("🔒 Não comprada", "Compra na Loja para equipar").
- **Passe (`PassPage`):** níveis grátis e premium, botão de comprar o premium, desafios diários e semanais.
- **Vestuário (`WardrobePage`):** editor de personagem com as secções de `Config.Wardrobe`, em três áreas (cartões no topo): **Físico** (secções `base`, `face`, `hair`, em pílulas; campos agrupados por tema com barra do valor), **Roupa** (`clothes`) e **Acessórios** (`props`); uma secção com outro id vai para a Roupa (`AREA_OF` no WardrobePage). Cada secção continua a escolher a sua câmara. Grava pelo esx_skin.
- **Loja (`ShopPage`):** 4 ofertas diárias pessoais e o pacote do mês, numa vista grande ao estilo Valorant com o clone 3D.
- **Definições (`SettingsPage`):**
  - Geral: idioma, pedidos de amizade.
  - Gameplay: hitmarker, nome de quem matas, som de kill com pré-escuta, clima, hora do dia.
- **Ranking (`RankingPage`):** top 100 da temporada com a linha do próprio jogador fixa em baixo, rank atual, MMR e temporada com contagem decrescente.

### Painéis e modais

- **`FriendsPanel`:** gaveta à direita com 440 px de largura, ao estilo Fortnite.
  - Em cima, o formulário para adicionar por ID fixo.
  - Separadores **Amigos** (online primeiro; convidar, bloquear, remover), **Pedidos** (com contador dos recebidos; aceitar, recusar, bloquear; cancelar os enviados) e **Bloqueados** (desbloquear).
  - Fecha com Esc, ao começar uma partida e quando o lobby fecha.
- **`InviteStack`:** convites recebidos, com contagem decrescente.
- **`NamePrompt`:** escolha obrigatória do nome na primeira entrada.
- **`VetoScreen`:** banimento de mapas.
- **`ResultScreen`:** resultado da partida, com a variação de MMR e o rank. Daqui abre-se o `ReportModal` para reportar alguém da partida.
- **`Toasts`:** notificações.

---

## 8. Grupos, matchmaking e banimento de mapas

### Grupos (`server/party.lua`)

- **Todo o jogador carregado está sempre em exatamente um grupo.** Sozinho, é um grupo de 1. `MaxSize = 5`.
- Convite por `pid` ou `source`. O servidor verifica:
  - throttle (2 s);
  - alvo existe e não é o próprio;
  - quem convida é o líder;
  - o grupo não está cheio;
  - os dois estão disponíveis;
  - o alvo ainda não está no grupo;
  - **nenhum dos dois bloqueou o outro** (`Friends.IsBlocked`).
- Os convites expiram ao fim de 60 s (`invites[target][partyId] = expiresAt`).
- Ações: `respond` (aceitar ou recusar), `kick` e `promote` (só o líder), `leave`.
- Se o líder sai, o líder passa ao membro seguinte.
- **Voz de grupo:** liga ou desliga por jogador. Cada grupo usa o canal de chamada do pma-voice `VoiceChannelBase (50000) + party.id`, e fala-se com a tecla normal de voz.
- **Chat de grupo:** só no lobby. Limpa caracteres de controlo e corta a 120 caracteres (UTF-8), com 600 ms entre mensagens. O servidor reenvia a todos os membros.
- A payload do grupo inclui os membros (`id, pid, name, status, isLeader, voice, rank, skin, skinRev`) e a procura (`queue = { mode, elapsed }`).

### Modos (`Config.Modes`)

| id | equipa | mapas |
|---|---|---|
| `1v1` | 1 | construction, docks, quarry |
| `2v2` | 2 | construction, docks, refinery, quarry |
| `5v5` | 5 | docks, refinery, construction, airport, quarry |

Para adicionar um modo, adiciona-se uma entrada. Cada modo precisa de pelo menos `Config.Veto.MapsOffered` (3) mapas; há asserts em `maps.lua`. **Todas as partidas são competitivas** e mexem no MMR: não há modo casual.

### Matchmaking (`server/matchmaking.lua` + `server/matchmaker.lua`)

- Só o líder inicia a procura. O grupo tem de caber no modo, todos têm de estar `available` e com nome escolhido. Qualquer membro pode cancelar.
- Uma fila por modo. Entrada: `{ partyId, members, size, mmr = média do grupo, joinedAt }`.
- De 2 em 2 segundos, `Matchmaker.Find(lista, teamSize, now)` corre e é uma função pura:
  - **O grupo mais antigo (âncora) entra sempre** e fica na equipa A. Assim não há starvation nem soluções espelhadas.
  - Só entram grupos dentro da janela de MMR: `min(1000, 150 + 50 × (espera // 10 s))`.
  - Avalia no máximo 10 grupos.
  - **Os grupos nunca são divididos.**
  - Faz uma procura com backtracking (orçamento de 20 000 nós) pela menor diferença de MMR médio entre equipas e para quando chega a ≤ 50.
- Quando encontra equipas, tira-as da fila e chama `Matches.Create`. Os contadores por modo são difundidos a todos (`pvp:mm:counts`) quando mudam.
- Se um membro sai do servidor, a procura do grupo é cancelada.

### Banimento de mapas (`server/matches.lua`)

1. **draw (5 s):** as equipas são sorteadas para atacantes e defensores, e é sorteado quem bane primeiro. São oferecidos 3 mapas ao acaso da lista do modo.
2. **veto (30 s por vez):** cada equipa bane um mapa à vez (qualquer membro da equipa da vez pode banir). Se o tempo acabar, é banido um mapa ao acaso.
3. **ready (5 s):** mostra o mapa que sobrou.
4. `Matches.Start` → `Game.Start(match)`.

Se alguém sai durante esta fase, a partida é cancelada e todos voltam a `available`.

---

## 9. Gameplay (`server/game.lua` + `client/game.lua`)

O servidor é autoritário. O dinheiro, as armas, os consumíveis, as fases e o resultado só existem no servidor. O client executa (spawn, animações, vida) e reporta a sua própria morte.

### Início

- Cada partida corre no routing bucket **`Config.Game.BucketOffset + match.id`** (1 000 000 + id), sem população e com entity lockdown `relaxed`: os clients não criam entidades por script.
- Cria-se a linha em `pvp_matches` (`DB.CreateMatch`).
- O client recebe `pvp:game:start` com a zona. Fecha o lobby e aplica **o clima e a hora escolhidos nas Definições, só no ecrã dele** (`SetOverrideWeather`, `NetworkOverrideClockTime` em todos os frames).

### Rondas

| Fase | Duração | O que acontece |
|---|---|---|
| `buy` | 10 s | Spawn: o servidor manda `pvp:game:spawn` e o client corrige a altura ao chão e vira o jogador para o centro. Os jogadores ficam **congelados**. Menu de compra na tecla **B**. |
| `live` | 180 s | O servidor entrega as armas (`giveWeapons`) com os acessórios do Loadout e veste o **colete grátis (100 de armadura)**. Combate. |
| `end` | 6 s | Mostra quem ganhou a ronda e paga o dinheiro. |

- A ronda acaba quando uma equipa fica sem vivos. Se o tempo acabar, ganha a equipa com mais vivos; com empate, ganham os defensores.
- **Zona:** fora do círculo do mapa perdem-se 10 de vida por segundo (aplicado no client). Há um marcador vermelho no mundo e um aviso no HUD.
- **Intervalo:** depois de `RoundsToWin - 1` rondas, as equipas trocam de lado (`Game.SwapSides`; o resultado acompanha a equipa), a economia volta ao início e as armas perdem-se.
- **Vitória:** chegar a `RoundsToWin` com 2 rondas de vantagem.
  - ⚠️ **`Config.Game.RoundsToWin = 13` é um valor de TESTE.** O comentário diz para voltar a 10 quando o servidor abrir. A descrição do 5v5 diz "10 rondas".
- **Prolongamento:** quando as duas equipas chegam a `RoundsToWin - 1`, ganha quem tiver 2 rondas de vantagem. Cada ronda de prolongamento dá pelo menos 5000 de dinheiro. Ao fim de 6 rondas de prolongamento, a ronda seguinte decide (morte súbita). A lógica está em `Game.Winner` / `Game.InOvertime` e tem asserts.

### Economia (`Config.Economy`)

- Dinheiro inicial 800, máximo 9000.
- Kill: +200. Ronda ganha: +3500 para cada jogador da equipa.
- Ronda perdida: 2700 / 2900 / 3100 conforme as derrotas seguidas (1, 2, 3 ou mais).
- Colegas de equipa veem o dinheiro uns dos outros em tempo real. Os adversários só veem o valor do início da ronda.
- O HUD mostra o **mínimo garantido na próxima ronda** (`Game.NextMinMoney`).
- **Compra (`Game.Buy`):** uma arma por categoria (`primary`, `pistol`). Trocar por outra na mesma ronda devolve o dinheiro da anterior. Comprar a pistola grátis equivale a vender a outra.
- **Venda (`Game.Sell`, como no Valorant):** só o que foi comprado nesta ronda, com reembolso total.
- **Quem morre perde as armas e os consumíveis.** Quem sobrevive mantém-nos na ronda seguinte.

### Armas (`shared/weapons.lua`)

| id | categoria | preço |
|---|---|---|
| `pistol` (WEAPON_PISTOL) | pistol | 0 (**grátis**, `default = true`) |
| `pistol50` | pistol | 700 |
| `microsmg` | primary | 1250 |
| `combatpdw` | primary | 1600 |
| `assaultsmg` | primary | 1900 |
| `bullpuprifle` | primary | 2500 |
| `specialcarbine` | primary | 2900 |
| `advancedrifle` | primary | 3000 |
| `bullpuprifle_mk2` | primary | 3100 |
| `specialcarbine_mk2` | primary | 3300 |
| `knife` (WEAPON_KNIFE) | melee | 0 — **sempre entregue, nunca à venda nem vendável** |

- Pistolas têm 120 balas, principais 300.
- `weapon.hashKey` é o hash sem sinal (`& 0xFFFFFFFF`), usado para comparar com hashes vindos do jogo.
- Para adicionar uma arma: uma entrada aqui, o ícone em `web/public/weapons/gta/<nome>.webp` e o mapa `GTA_ICON` em `BuyMenu.tsx` se o nome for diferente do id. Opcionalmente, acessórios em `shared/loadout.lua`, skins em `weaponskins.lua` e tradução em `lang.lua`.

### Barra de armas e teclas (client)

| Tecla | Comando | Ação |
|---|---|---|
| 1 | `pvp_slot1` | arma principal |
| 2 | `pvp_slot2` | pistola |
| 3 | `pvp_slot3` | faca |
| 4 | `pvp_slot4` | adrenalina |
| 5 | `pvp_slot5` | colete |
| 6 | `pvp_slot6` | medkit |
| B | `pvp_buy` | menu de compra |
| TAB (segurar) | `+pvp_scoreboard` | tabela da partida |
| Z | (Definições) | marcar (ping): ponto para onde se aponta, só para a equipa (`client/ping.lua`, `server/ping.lua`) |

- Todas usam `RegisterKeyMapping`, por isso cada jogador pode mudá-las nas teclas do FiveM.
- A roda de armas e as teclas nativas de troca ficam desativadas.
- Recuo ao disparar de dentro de veículos: `Config.Game.VehicleRecoil` (subida da câmara por tiro, por tipo de arma, e um pouco de abanão). A pé fica o recuo normal do GTA.
- Os ataques corpo a corpo (controlos 140–142) **só funcionam com a faca na mão**: não há coronhadas. Além disso, o servidor cancela todo o dano `WEAPON_UNARMED`.

### Consumíveis (`Config.Game.Items`)

| id | tecla | preço | máx. | efeito |
|---|---|---|---|---|
| `adrenaline` | 4 | 200 | 2 | +10 de vida, sprint ×1.2 durante 10 s (barra de 1,5 s) |
| `vest` | 5 | 1000 | 1 | armadura 100, aplicada **no servidor** (barra de 2,5 s) |
| `medkit` | 6 | 400 | 1 | cura total (barra de 3,5 s) |

- Usar um item: barra de progresso no client (`lib.progressBar`, cancelável) → `pvp:game:use` → o servidor confirma e desconta → o client aplica a vida ou o sprint. O servidor não consegue mudar a vida, por isso essa parte é feita no client.
- **Colete:** todos começam cada ronda com 100 de armadura grátis (`SpawnArmour`). Quem **faz uma kill e não tem nenhum colete no inventário ganha um** (`Game.KillVest`). Esse colete não se pode vender porque não foi comprado.

### Mortes, kills e assistências

- O client deteta a própria morte e envia `pvp:game:died(killerId, causa, headshot, assisters)`. Headshot quer dizer que o último osso atingido foi 31086.
- **O servidor valida o autor da kill:**
  - está na partida, é da outra equipa e não saiu;
  - a arma é uma das que o servidor **lhe entregou nesta vida**, ou na vida anterior se os dois morreram ao mesmo tempo (`lastWeapons`);
  - a distância é ≤ 350 m.
  - Se algo falhar, a kill não conta para ninguém e fica registada na consola.
- Kill válida: +1 kill, +200 de dinheiro, headshot, estatística da arma, **XP da arma** (`PVP.GrantWeaponXp`) e colete por kill.
- Assistências: a vítima envia quem a atingiu nesta vida (máximo 10). O servidor conta só adversários diferentes do autor.
- Feed de kills para todos. O autor ouve o som de kill e vê o hitmarker de kill, se tiver isso ativado.
- **Espectador:** depois de morrer (2 s), segue um colega de equipa vivo. Clique esquerdo passa ao seguinte, clique direito ao anterior.

### Anti-batota (validação de tiros)

O handler `weaponDamageEvent` no servidor vê cada tiro que acerta noutro jogador e **cancela o dano** (`CancelEvent`) quando:

- É dano desarmado (sempre cancelado).
- Quem dispara já saiu, ou está morto há mais de 500 ms (`TradeWindow`; a troca de tiros simultânea é permitida). Fora da fase `live`, o dano é cancelado sem ficar suspeito.
- A arma não foi entregue pelo servidor.
- O acerto é a mais de 350 m.
- Há mais de 15 acertos num segundo (janela deslizante).

Cada tiro rejeitado (exceto o caso "fora da fase") conta como suspeito. Ao **5.º** suspeito numa partida, é enviado **um** alerta para o Discord (`Reports.Anticheat`) com os motivos. Os acertos válidos contam para as estatísticas da arma.

### Dano e headshots (`Config.Game.Damage`)

As armas de fogo usam o dano da config, não o do GTA. Num acerto válido, o `weaponDamageEvent` cancela o dano do jogo e calcula-o com `Game.Damage(def, distância, headshot)`:

- Headshot = `data.hitComponent == Config.Game.HeadComponent` (20, a cabeça). Decidido pelo servidor.
- Além de `range`, o tiro não faz dano. Headshot até `headshotDistance` com `headshotInRangeInstaKill` mata logo; senão, dano × `headshotDamageMultiplier`.
- `damageFalloff`: o dano cai a direito de 100 % em `minDistance` até `falloffFactor` em `maxDistance`.
- A vítima recebe `pvp:game:damage` e tira a vida (o colete absorve primeiro, exceto na cabeça). Quem disparou recebe `pvp:game:hitConfirm` (hitmarker).
- A morte usa o último acerto (`lastHit`, 3 s) como autor e arma; o headshot da kill é o que o servidor registou (`victim.lastHit`), não o do client.
- A faca (sem entrada na config) continua com o dano do GTA. Fogo amigo continua ligado, como antes.
Além disso, de 2 em 2 segundos o servidor verifica a arma na mão de cada jogador vivo. Se não for uma arma entregue, volta a entregar as armas certas, o que remove a arma ilegal.

### Fim da partida (`finishGame`)

- **MMR (por desempenho, `Game.MmrBreakdown` + `Ranks.Performance`):** vitória +28, derrota −20, abandono −70 (−20 − 50, sem bónus). Quem acabou a partida ganha um bónus, na vitória e na derrota: +1 por abate (máx. 8), +1 a cada 2 assistências (máx. 3), +1 a cada 3 headshots (máx. 3), +1 a cada 600 de dano (máx. 3), MVP +4, acima da média da própria equipa (abates + assistências/2) +3; total do bónus limitado a +12 (linha "Limite do bónus"). Equipa com menos jogadores perde metade. As linhas vão no `mmrLines` do resultado. Nunca abaixo de 0.
- **MVP:** quem tem mais kills; em empate, o que tem menos mortes. Quem saiu não pode ser MVP.
- `DB.SaveMatch` grava tudo numa **única transação**: `pvp_matches` (finished, resultado, vencedor), `pvp_match_players` (com MMR antes e depois), `pvp_stats`, `pvp_ranking` (MMR, pico, vitórias/derrotas, sequência de vitórias) e `pvp_penalties` (abandono). A mesma conta ligada duas vezes conta uma só vez.
- Depois: `Ranking.Invalidate()`, `Progression.OnMatchFinished` (desafios e XP do passe; quem abandonou não conta), estatísticas por arma (`pvp_weapon_xp.kills/headshots/hits`) e `lastMatch` guardado em cada jogador (para reportar a partir do ecrã final).
- Os jogadores voltam ao bucket do lobby, ficam sem armas nem colete e recebem `pvp:game:result`. O client faz `stop()` (repõe o clima e a hora) e abre o lobby com o `ResultScreen`.
- **Abandono:** quem sai fica `left`. Uma equipa sem ninguém perde a partida de imediato.

---

## 10. Ranks, MMR, ranking e temporadas

### Ranks (`shared/ranks.lua`)

- Todos começam com MMR 0 (Bronze). **Sem divisões** (pedido do Antonio): um rank por faixa de MMR.

| Rank | MMR |
|---|---|
| Bronze | 0–149 |
| Prata | 150–349 |
| Ouro | 350–599 |
| Platina | 600–899 |
| Diamante | 900–1249 |
| Esmeralda | 1250–1649 |
| Mestre | 1650+ |

`Ranks.FromMMR(mmr)` devolve `{ id, name, color, mmr, min, max, progress, toNext }` (progress até ao rank seguinte). Os limites só baixaram em relação à tabela antiga (assert): ninguém desceu de rank com a mudança. Emblemas em `web/src/components/RankBadge.tsx` (SVG próprios, um por rank; `?aba=ranking&emblemas` no `npm run dev` mostra-os todos).

### Ranking

- **Um só MMR geral** para todos os modos (`Config.RankingKey = 'geral'`, guardado em `pvp_ranking.mode`).
- As linhas antigas por modo foram juntadas nesta pelo `DB.Migrate`.
- Top 100 em cache durante 30 s, limpo a cada partida gravada.

### Temporadas (`server/seasons.lua`)

- A temporada ativa vem de `pvp_seasons.active = 1`. `Config.Season` é preenchido no arranque.
- Cada temporada dura 60 dias.
- Quando `ends_at` passa (verificado de minuto a minuto), ou com o comando `pvp_newseason`, `Seasons.Rollover()` faz tudo **numa única transação**:
  1. snapshot em `pvp_season_history` (rank final, só quem jogou);
  2. **Coins por rank final:** bronze 100, prata 200, ouro 350, platina 500, diamante 750, esmeralda 1000, mestre 1500;
  3. fecha a temporada e abre `Temporada N+1`;
  4. **reset parcial do MMR:** novo = 0 + 50% do anterior.
- Os jogadores ligados são atualizados e notificados.
- O passe de batalha e os seus resgates são **por temporada** (`season_id`).

---

## 11. Progressão: desafios e passe de batalha (`server/progression.lua`)

### Desafios

- **3 diários e 3 semanais.** São os mesmos para todos os jogadores.
- São sorteados de forma determinística a partir do número do dia ou da semana (UTC; a semana começa à segunda).
- Contam no fim de cada partida terminada. Quem abandona não conta.
- Estatísticas possíveis: `kills, headshots, assists, matches, wins, mvps, kills_pistol, kills_primary, kills_melee`. As três últimas vêm da categoria da arma.
- Cada desafio paga Coins e XP do passe **uma única vez**. Isto é garantido por `UPDATE ... SET completed = 1 WHERE completed = 0 AND progress >= goal`: só um pedido consegue mudar a linha.
- A lista de desafios possíveis (`Config.Challenges.Pool`) está na config, com objetivos e recompensas.

### Passe de batalha (`Config.BattlePass`)

- 20 níveis, 1000 XP por nível. Nível = XP // 1000, até 20.
- XP: 100 por partida terminada, +150 por vitória, mais o XP dos desafios.
- **Grátis:** 50 Coins por nível, 150 nos níveis múltiplos de 5.
- **Premium:** custa **1500 Coins**. Dá 100 Coins por nível, exceto nos níveis **5, 15 e 20**, que dão as skins **Winter Gala** (Pistola, Combat PDW, Espingarda Avançada). A SMG e a Pistola MK2 foram removidas do servidor; quem já tinha a skin da SMG fica com ela no inventário, sem efeito.
- **O pacote Winter Gala é exclusivo do passe** (ver §12).
- Resgatar: `pvp:pass:claim { level, track }`. O servidor verifica o nível e o premium. A chave primária de `pvp_battlepass_claims` impede receber duas vezes. As Coins ou a skin e o log ficam na mesma transação.
- Comprar o premium: transação que desconta as Coins (a coluna `coins UNSIGNED` faz a transação falhar se o saldo não chegar), regista no log e marca `premium = 1`.

---

## 12. Loja, Coins e cosméticos

### Coins

- Moeda premium guardada em `pvp_players.coins` (`INT UNSIGNED`, nunca negativa).
- Todos os movimentos ficam em `pvp_coin_log` (`reason`: tebex, shop, refund, admin, reward; mais `reference`).
- `Coins.Add(src, n, reason, ref)` é o único caminho para jogadores ligados.
- Fontes atuais: desafios, passe grátis/premium, recompensas de temporada, comando de admin e reembolsos.
- **Tebex ainda não está integrado.** Existem a tabela `pvp_tebex_transactions` e o valor 'tebex' no enum, mas não há código. A integração futura tem de validar no servidor e usar `transaction_id` único.

### Catálogo (`shared/shop.lua`)

- Só há **skins de armas** (categoria `weapon_skin`).
- O id é `skin:<weaponId>:<tema>`, ex.: `skin:pistol50:rally`.
- **50 skins** no total (há um assert que confirma este número).
- O preço vem da raridade do tema:

| Raridade | Preço | Temas |
|---|---|---|
| Comum | 1000 | Field Worn, Heirloom |
| Incomum | 2000 | Rally Sport, Site Crew |
| Rara | 3500 | Sunken, Insert Coin |
| Épica | 5000 | Boiler Works, Cryo Lab, Ossuary |
| Lendária | 8000 | Winter Gala, Sugar Rush, Emberforge |

- O ícone de cada skin é `skins/icons/<modelo sem "w_vg_">.webp`.
- `Shop.SkinData[model]` guarda os dados de desenho (efeitos e peças que rodam) para o client.
- A faca **não tem skins**: o skinforge não tem nenhuma para ela. As skins de faca estão previstas para o futuro.

### Loja diária e pacote do mês (`server/shop.lua`)

- **4 ofertas diárias pessoais** (`Shop.DailyFor`). São determinísticas por (jogador, dia do servidor), não precisam de tabela e não mudam com restarts.
- As ofertas diárias **excluem**:
  - itens comprados antes de hoje (comprar uma oferta não muda as outras);
  - **skins exclusivas do passe**;
  - **skins do pacote deste mês**.
- **Pacote do mês:** roda pela lista `Shop.Bundles` (`(ano × 12 + mês − 1) % #pacotes`).
  - O preço é calculado só sobre os itens que o jogador ainda não tem, com desconto e arredondado às 50 Coins abaixo.
  - Também se pode comprar cada item do pacote em separado, a preço normal.
- **7 pacotes na loja:** Sunken (25%), Emberforge (30%), Insert Coin (25%), Rally Sport (25%), Cryo Lab (25%), Sugar Rush (30%), Boiler Works (25%).
- **Winter Gala** é o pacote do passe e não está na loja.
- **`Shop.PassOnly`** é construído a partir das recompensas `item` de `Config.BattlePass`. Regras:
  - As skins do passe **nunca aparecem na loja**: nem nas diárias, nem nos pacotes.
  - Uma compra pedida pelo client para uma delas é recusada (`ItemNotFound`).
  - Se um pacote da loja contiver uma skin do passe, um assert faz o resource falhar no arranque.
- **Compra (`pvp:shop:buy`):**
  - Um item solto tem de estar nas ofertas de hoje ou no pacote do mês. Com `{ bundle = true, id }`, compra o pacote atual (se o id já não for o do mês: `OfferExpired`).
  - Não se pode comprar duas vezes ao mesmo tempo (`buying[src]`).
  - `DB.Purchase` é atómico: inventário, desconto e log na mesma transação. A chave primária do inventário impede duplicados.
- Há um **reembolso automático** das antigas "pinturas" (tints), que foram removidas da loja. Corre em cada arranque e não paga duas vezes. Imprime uma linha `[pvp] Pinturas removidas: ...`.

### Skins de armas no jogo

- `pvp_equipped` (slot `weapon:<weaponId>`) guarda uma skin por arma. Uma chave estrangeira obriga a que o item esteja no inventário.
- Equipar (`pvp:wardrobe:equip`) exige ser dono da skin e que a skin seja da arma certa.
- `PVP.ShareSkins` publica as skins equipadas no **state bag `pvpSkins`** do jogador (`{ [weaponId] = modelo }`, só o servidor escreve).
- `client/weaponskins.lua` (adaptado do pack Skinforge) desenha o modelo da skin preso ao osso `Gun_GripR` da arma de cada jogador próximo:
  - a arma original fica com alpha 0 (não invisível, porque isso escondia também a skin);
  - há peças que rodam, luz e texturas animadas (o fumo de partículas foi removido) (vídeos em `web/public/skins/fx`, um por tema).
- **Só muda o aspeto.** Dano, munição e recuo ficam iguais.
- **Acessórios com o tema da skin** (`shared/weaponattach.lua`, modelos em `stream/attach`): com skin, os acessórios normais ficam escondidos debaixo dela. Por isso cada acessório equipado ganha uma peça do tema (154 modelos `w_vg_at_<peça>_<tema>`, 18 tipos de peça), presa à skin:
  - `SkinAttach.Parts[arma][acessório]` diz o tipo de peça; `SkinAttach.Anchors[modelo]` tem os pontos de encaixe de cada skin (boca do cano, topo, lado, punho, carregador e a inclinação dele);
  - na mão vê-se com `HasPedGotWeaponComponent` (atualiza com a arma na mão); na Loja e nos Loadouts com `HasWeaponGotWeaponComponent` no clone 3D;
  - as peças usam as texturas `vgt_<tema>` das skins (o `stream/attach/clutch_attach.ytyp` aponta para elas), por isso o brilho animado também passa para elas;
  - foram geradas no Blender 5.3 + Sollumz com os scripts em `tools/skin-attach` (ver o README dessa pasta).
  - **as skins estão partidas em peças**: o corpo é `stream/attach/w_vg_cr_<skin>.ydr` (sem carregador nem ponta do cano; nome novo porque o jogo guardava em cache os modelos antigos com o mesmo nome). Os `stream/w_vg_<skin>.ydr` originais ficam como estavam. A ponta do cano (`w_vg_pc_mz_*`) só aparece sem silenciador, freio ou cano pesado. O carregador (`w_vg_pc_mag_*`) só aparece sem carregador alargado ou tambor. O carregador alargado é o próprio carregador da skin, mais comprido (`w_vg_at_magx_*`). Nas pistolas e na Micro SMG o carregador está no punho, por isso o alargado é uma peça que sai por baixo;
  - a Bullpup MK2 e a Espingarda Avançada perderam a mira que vinha no modelo da skin (pedido do Antonio). Na Combat PDW, o punho que vem na skin (`w_vg_pc_grip_*`) sai quando há punho equipado. Os originais do pack estão em `D:\Skinforge_FULL_310_skins`.

### Aparência do personagem

- Guardada pelo **esx_skin** em `users.skin`. A tabela `pvp_appearance` existe mas não é usada.
- O editor só aceita os campos de `Config.Wardrobe`:
  - **Base:** sexo, pais, semelhança, tom de pele, olhos.
  - **Cara:** 20 valores de -10 a 10.
  - **Cabelo:** cabelo, cores, sobrancelhas, barba.
  - **Roupa:** casaco, t-shirt, braços, calças, sapatos, máscara, colar.
  - **Acessórios:** chapéu, óculos, brincos, relógio, pulseira.
- O servidor junta só os campos editáveis e inteiros com a skin guardada (`PVP.MergeSkin`). O resto vem sempre da base de dados.
- Só se pode gravar estando `available`. Os limites reais de cada campo são lidos no client a partir do modelo.

---

## 13. Pasta skinforge e como adicionar skins

`resources/skinforge` **não é iniciado**. É a fonte dos modelos:

- `data/skins.lua`: blocos `SkinGuns` com os dados de cada skin (modelo, `kind`, `fx`, `sp`).
- `stream/*.ydr`: os modelos.
- `html/icons/*.webp`: os ícones.

Para adicionar skins a uma arma do pvp:

1. Copiar os `.ydr` de `skinforge/stream` para `pvp/stream` (as texturas `vgt_*.ytd`, as peças `w_vg_p_*.ydr` e o `skinforge.ytyp` já lá estão).
2. Copiar os ícones para `pvp/web/public/skins/icons`.
3. Copiar o bloco `SkinGuns` da arma, tal como está, para `shared/weaponskins.lua`. O `weapon` tem de corresponder ao `hash` de uma arma de `weapons.lua`.
4. Atualizar o assert de contagem em `shared/shop.lua` (atualmente 60).
5. Opcional: pôr as skins em pacotes ou no passe.
6. Correr `refresh` e depois `restart pvp`, porque mudam ficheiros em stream.

---

## 14. Loadout (níveis e acessórios de arma)

- Cada arma tem o seu XP (`pvp_weapon_xp`): **+100 por kill e +50 extra por headshot**.
- 10 níveis, com o XP total por nível: 0, 300, 700, 1200, 1800, 2600, 3600, 4800, 6200, 8000.
- Quando uma arma sobe de nível, aparece uma notificação.
- Slots de acessório: `sight` (mira), `muzzle` (boca do cano; o silenciador e os freios de boca ocupam o mesmo encaixe), `barrel` (cano), `mag` (carregador), `grip` (punho), `flash` (lanterna).
- `Loadout.Weapons[weaponId]` lista os acessórios de cada arma com o componente do GTA (confirmado na lista do ESX) e o nível necessário. A faca não tem acessórios.
- Equipar (`pvp:loadout:attach`) verifica o nível. Na entrega das armas, `PVP.WeaponComponents` **volta a confirmar o nível**.

---

## 15b. Admin (`server/admin.lua`, `client/admin.lua`, aba Admin)

- É admin quem tem a ACE `command.pvp_admin` (o `group.admin` do server.cfg já a tem via `add_ace group.admin command allow`). `Admin.Is(src)` usa `IsPlayerAceAllowed`.
- O `pvp:getLobbyData` envia `admin = true` só para mostrar a aba; **cada callback `pvp:admin:*` volta a verificar** a permissão e tem throttle.
- Ações: lista de jogadores online, expulsar (`DropPlayer`), banir por ID fixo (1 h, 1 d, 7 d, 30 d ou permanente; online ou offline), desbanir, histórico de bans, reports, terminar partida, assistir partida, sair do lobby (`/lobby` para voltar).
- Todas as listas têm pesquisa: jogadores e partidas (por jogador, ID, modo, mapa) filtram na NUI; bans e reports pesquisam na BD (`admin:get` recebe `{ bans, reports }`, LIKE com `%`/`_` escapados, 100 resultados).
- Cada ban abre o detalhe: motivo, data, duração, fim, tempo restante, staff, estado (ativo, expirado, desbanido por quem e quando).
- Reports (`pvp_reports`): os dos jogadores e os alertas anti-batota. Detalhe com alvo, autor, motivo, detalhes, partida, data e estado. "Resolver" fecha-o; "Banir" preenche o formulário. Banir um jogador resolve os reports abertos contra ele.
- Não se pode expulsar/banir outro admin nem a si próprio.
- `pvp_bans(id, identifier, reason, banned_by, expires_at NULL = permanente, created_at, unbanned_by, unbanned_at)`: histórico, uma linha por ban. Ativo = não desbanido e não expirado. Um ban novo revoga o ativo.
- Cada ban tem um **Ban ID** (`pvp_bans.id`), mostrado na aba, na mensagem de ban ao ligar e pesquisável (`#12` ou `12`).
- **Anti-evasão:** cada ligação grava em `pvp_player_ids` todos os identificadores (`license`, `license2`, `steam`, `discord`, `xbl`, `live`, `fivem`, `ip`) e os tokens de hardware do FiveM (`token:…`, HWID). Ao banir, todos os da conta vão para `pvp_ban_ids`. Ao ligar, basta **um** coincidir com um ban ativo para a ligação ser recusada; os identificadores novos dessa tentativa passam a pertencer ao ban (cada tentativa de evasão alarga o ban). Ao banir, outras contas online que partilhem um identificador também são expulsas. Admins (ACE) nunca são bloqueados por identificadores partilhados.
- Os identificadores, IPs e tokens nunca são enviados para a NUI: a aba mostra só quantos são e quantas outras contas os partilham. Verificado em `playerConnecting` com deferrals (o identifier é o do ESX: license sem prefixo).
- Terminar partida = `Game.Cancel(matchId)`: a partida fica `cancelled` na BD, ninguém ganha/perde MMR, XP ou desafios; os jogadores voltam ao lobby sem ecrã de resultado (`pvp:game:cancelled`).
- Assistir = `Game.Spectate`: o admin passa para o bucket da partida, invisível e congelado, com o estado `in_match` (não pode ser convidado nem entrar na fila). O client segue um jogador vivo com `NetworkSetInSpectatorMode` e mantém o próprio PED por baixo dele para o OneSync continuar a enviá-lo. Setas ←/→ trocam de jogador, Backspace sai. Quando a partida acaba o admin volta sozinho ao lobby.
## 15. Amigos, bloqueios e reports

### Amigos (`server/friends.lua`)

- `pvp_friends` tem uma linha por relação (`identifier` = quem pediu) com `status` `pending` ou `accepted`.
- Adicionar por **ID fixo**:
  - Se o outro já tinha pedido, a amizade fica logo aceite.
  - Se o alvo tiver **"Pedidos de amizade" desligado** nas Definições, o pedido é recusado (`FriendRequestsOff`). A definição é lida da memória se o alvo estiver online, ou da BD se não estiver. Esta opção existe para proteger streamers de spam.
  - Máximo de 100 entre amigos e pedidos.
- `friends:get` devolve `friends` (online primeiro, com estado), `incoming`, `outgoing`, `blocked` e `max`. Os jogadores ligados recebem `pvp:friends:changed` quando algo muda.

### Bloqueios

- `pvp_blocks(identifier, blocked_identifier)`.
- Bloquear apaga a amizade e os pedidos entre os dois e insere o bloqueio na mesma transação.
- `Friends.IsBlocked(a, b)` verifica **os dois sentidos** e impede pedidos de amizade e convites de grupo.

### Reports (`server/reports.lua`)

- Motivos: batota, comportamento tóxico, antijogo, nome ofensivo, outro.
- Pode reportar-se alguém da **última partida** (por `source`, a partir do ecrã de resultado) ou qualquer conta pelo **ID fixo**.
- Limites: 60 s entre reports, 10 min para voltar a reportar o mesmo jogador, descrição até 300 caracteres (limpa e sem crases).
- Vai para o **webhook do Discord** (convar `pvp_reports_webhook`; só aceita URLs `discord.com/api/webhooks/`) como embed, com `allowed_mentions` vazio para que `@everyone` nunca notifique.
- Todos os reports (e os alertas anti-batota) ficam na tabela `pvp_reports` e aparecem na aba Admin; os admins ligados recebem um aviso. O webhook do Discord é opcional.
- Os alertas anti-batota automáticos usam o mesmo webhook.

---

## 16. Definições do jogador (`Config.Settings`, `server/settings.lua`)

Guardadas em JSON em `pvp_settings`. **`Settings.Sanitize`** aceita só as chaves dos valores por defeito, com o tipo certo, e verifica-as contra as listas.

| Chave | Por defeito | Efeito real |
|---|---|---|
| `language` | `'pt'` | idioma da NUI e das mensagens (`pt`, `en`) |
| `hitmarker` | true | números do dano a flutuar onde acertas |
| `killName` | true | "KILLED nome" por baixo da mira ao matar, no FFA, nas partidas e na Ruína (`PVP.KillName`, `client/killx.lua`; NUI `KillName`) |
| `killSound` / `killSoundId` | true / `'perfect'` | som nativo do GTA ao matar (5 opções, com pré-escuta) |
| `weather` | `'EXTRASUNNY'` | clima nas partidas, só no próprio ecrã (8 opções) |
| `hour` | 12 | hora nas partidas, só no próprio ecrã (6, 9, 12, 16, 19, 22, 2) |
| `friendRequests` | true | aceitar ou não pedidos de amizade |

---

## 17. Idiomas e textos

- **O texto de origem é sempre português.** As mensagens do servidor estão em `Config.Text`; os labels nas configs.
- `shared/lang.lua` → `Lang.en['texto pt'] = 'texto en'`. `Lang.T(texto, lang)` traduz e, se não houver tradução, devolve o texto em português.
  - Cuidado com apóstrofos dentro de strings `'...'` em Lua: usar `"..."`.
- `web/src/i18n.ts` → `t('texto pt')` com o dicionário `en` da NUI. **Chaves duplicadas partem o `tsc`.** O dicionário de `lang.lua` também é enviado à NUI (`lang = { en = Lang.en }`) para traduzir os labels das configs.
- Para adicionar um idioma: uma entrada em `Lang.List`, mais um dicionário em `lang.lua` e outro em `i18n.ts`.

---

## 18. Base de dados (resumo das tabelas)

Todas usam o `identifier` do ESX e têm chaves estrangeiras para `pvp_players` com `ON DELETE CASCADE`. `sql/install.sql` tem a estrutura completa. `DB.Migrate()` cria as tabelas novas e atualiza bases antigas no arranque: colunas `pid` e `nickname`, estatísticas por arma, junção do ranking por modo.

| Tabela | Conteúdo |
|---|---|
| `pvp_seasons` | temporadas (id, name, starts_at, ends_at, active) |
| `pvp_players` | conta: identifier, **pid**, name (FiveM), **nickname**, **coins**, **playtime** (segundos de jogo), datas |
| `pvp_stats` | totais: kills, deaths, assists, headshots, matches_played, wins, losses, mvps |
| `pvp_ranking` | por (identifier, season_id, mode='geral'): mmr, peak, wins, losses, streaks |
| `pvp_season_history` | snapshot final da temporada + `rewarded` |
| `pvp_matches` | partidas (modo, mapa, estado, resultado, vencedor) |
| `pvp_match_players` | participação + MMR antes e depois + mvp/abandono |
| `pvp_penalties` | penalizações (hoje só `abandon` é escrito) |
| `pvp_inventory` | itens possuídos (item_id, source: shop/tebex/reward/admin, acquired_at) |
| `pvp_equipped` | skin equipada por slot `weapon:<id>` (FK para o inventário) |
| `pvp_appearance` | **não usada** (a aparência está em `users.skin`) |
| `pvp_settings` | JSON das definições |
| `pvp_tebex_transactions` | pronta, **sem código** |
| `pvp_coin_log` | livro de movimentos de Coins |
| `pvp_weapon_xp` | XP + kills/headshots/hits por arma |
| `pvp_weapon_attachments` | acessório por (arma, slot) |
| `pvp_challenge_progress` | progresso por (período `dN`/`wN`, desafio) + completed |
| `pvp_battlepass` | XP e premium por temporada |
| `pvp_battlepass_claims` | recompensas recebidas (nível, track) |
| `pvp_friends` | amizades e pedidos |
| `pvp_blocks` | bloqueios |
| `pvp_bans` | bans com histórico (aba Admin) |
| `pvp_reports` | reports e alertas anti-batota (aba Admin) |
| `pvp_player_ids` | identificadores e tokens (HWID) vistos por conta |
| `pvp_ban_ids` | identificadores bloqueados por cada ban |

Regras usadas no código:

- Dinheiro e itens alteram-se sempre em **transações** (`MySQL.transaction.await`).
- `coins UNSIGNED` faz a transação falhar se o saldo ficar negativo.
- As chaves primárias impedem duplicados: inventário, resgates do passe, desafios.

---

## 19. Comandos de staff

Todos são restritos (`RegisterCommand(..., true)`): só funcionam na consola ou para quem tem o ace `command.<nome>`. No `server.cfg` isso é `group.admin`. **Recebem o ID fixo (pid)** de um jogador **online**.

| Comando | Uso |
|---|---|
| `pvp_givecoins <ID fixo> <quantidade>` | dá ou tira Coins (o saldo não pode ficar negativo) |
| `pvp_giveskin <ID fixo> <skin:arma:tema \| all>` | dá uma skin ou todas |
| `pvp_setweaponlevel <ID fixo> <arma \| all> <nível 1-10>` | define o nível de arma |
| `pvp_newseason` | fecha a temporada atual e abre a seguinte |

---

## 20. Mapas (`shared/maps.lua`)

| id | Nome | Centro | Raio |
|---|---|---|---|
| `docks` | Porto | (1015, -3105, 5.9) | 120 |
| `refinery` | Refinaria | (1700, -1620, 112.5) | 110 |
| `construction` | Estaleiro | (-150, -990, 29.3) | 75 |
| `airport` | Aeroporto | (-1200, -3350, 13.9) | 140 |
| `quarry` | Pedreira | (2950, 2800, 41) | 130 |

- Cada mapa tem um spawn por equipa (o z é aproximado; o client corrige-o para o chão). Há 2,5 m entre jogadores da mesma equipa, em círculo.
- As posições são aproximadas e devem ser afinadas em jogo.
- Imagem opcional em `web/public/maps/<id>.jpg`. Hoje não há nenhuma, e a NUI usa a cor do mapa.
- Para adicionar um mapa: uma entrada aqui e o id na lista `maps` de um ou mais modos.

---

## 21. Desenvolvimento, testes e deploy

### Compilar a NUI

```powershell
Set-Location -LiteralPath "D:\pvp\server-data\resources\[pvp]\pvp\web"; npm run build
```

- Para ver no browser: `npx vite --port 5179 --strictPort`. Os mocks (`mock.ts`) simulam o servidor.
- Se der `EPERM` na pasta `dist` logo depois de parar o Vite, basta repetir.

### Autoverificações

Muitos módulos têm blocos `assert` que correm no arranque: ranks, matchmaker, game (economia, compras, vendas, prolongamento, troca de lados, colete por kill, validação de tiros), loadout, settings, party, reports, progression, seasons, shop (ofertas diárias sem skins do passe nem do pacote ao longo de 40 dias), weapons, maps, utils. Se algum falhar, o resource não arranca e a consola mostra a linha.

### Aplicar alterações no servidor

- Só Lua ou NUI: `restart pvp`.
- Mudou o `fxmanifest.lua` ou ficheiros em `stream/`: `refresh` e depois `restart pvp`. Sem `refresh` aparecem erros como `attempt to index a nil value (global 'Seasons')`.

### Editar ficheiros em Windows/PowerShell

- Os caminhos têm `[pvp]`, que é um wildcard. Usar `-LiteralPath`.
- Os ficheiros estão em UTF-8 sem BOM.
- Scripts `.ps1` com texto acentuado precisam de ser gravados **com BOM** no Windows PowerShell 5.1.

---

## 22. Estado atual, limitações e coisas a lembrar

- ⚠️ `Config.Game.RoundsToWin = 13` é um **valor de teste**. Voltar a 10 antes de abrir.
- **Nada foi testado em jogo com vários jogadores reais** além dos testes do dono. Os asserts e o build passam.
- **Tebex por integrar.** Só existem a tabela e o enum.
- **`pvp_appearance` e a maior parte de `pvp_penalties` não são usadas.** Não há penalização por AFK nem banimentos temporários de fila.
- **Faca sem skins.** Previstas para o futuro.
- **Imagens de mapas** em falta (usa-se a cor).
- **Spawns e zonas dos mapas** são aproximados.
- **A mudança de temporada com partidas a decorrer** grava o MMR calculado da temporada antiga na nova. Está marcado no código como `shortcut:` e é aceitável porque é raro.
- **A rotação do pacote do mês depende do número de pacotes.** Adicionar ou remover pacotes muda o pacote do mês atual.
- **A loja diária depende da lista de skins disponíveis.** Mudar o catálogo, os pacotes ou o passe muda as ofertas de hoje para quem já as viu.
- O lobby usa um bucket por jogador (1000 + src). As partidas usam 1 000 000 + id. Os intervalos nunca se cruzam.
- A vida só pode ser alterada no client: medkit e adrenalina são aplicados no client **depois** de o servidor confirmar e descontar o item. A armadura é aplicada no servidor.

### Roupa (`Config.Clothing`, `shared/clothing.lua`, `server/clothing.lua`, `client/clothing.lua`)
- Cada peça é um item no inventário: `cloth:<m|f>:<campo>:<drawable>` (ter a peça dá todas as cores). Grátis: drawable 0 nos componentes, nada (-1) nos acessórios, braços, cara e cabelo.
- `pvp:wardrobe:saveSkin` recusa roupa que o jogador não tem (`Clothing.Unowned`). Na 1.ª entrada depois desta mudança cada jogador recebe as peças que tinha vestidas (`Clothing.Migrate`, marcador `cloth:migrated`).
- Obter: compra direta no Vestuário pelo preço da raridade (`pvp:clothing:buy`); caixa de roupa (`Clothing.GiveCrate`, peça aleatória por obter) nos níveis 3/8/13/18 do passe grátis e nos desafios semanais (`crate = true`).
- `/pvpfotos` (admin): mede quantas peças há (`data/clothing.json`, necessário para comprar e para as caixas) e fotografa cada uma num fundo verde com o screenshot-basic; a NUI tira o verde e o servidor grava `clothes/<m|f>_<campo>_<n>.webp`. Variantes: `/pvpfotos contar`, `/pvpfotos torso_1`, `/pvpfotos parar`. Depois: `refresh` + `restart pvp`.

---

## 23. Modo Ruína (só staff: `shared/ruin.lua`, `server/ruin.lua`, `server/ruin_inv.lua`, `server/ruin_bank.lua`, `server/ruin_staff.lua`, `server/ruin_cars.lua`, `client/ruin.lua`, `client/ruin_npcs.lua`, `client/ruin_body.lua`, `client/ruin_staff.lua`, `client/ruin_cars.lua`, `web/src/components/Ruin.tsx`)

- Mundo aberto com a identidade do Clutch (cores, letras e logótipo). **Regra:** o código não tem referências a outros servidores (nomes, comentários, textos, eventos); `git grep -i` antes de cada commit.
- Entra-se pelo Jogar (botão só para staff com `Config.Ruin.StaffOnly`), sem fila, na safe zone MAIN. O client escurece o ecrã, teleporta e só depois carrega o interior e mostra o jogo (`start` e `moveTo` em `client/ruin.lua`; o interior só acaba de carregar com o jogador lá); no fim avisa o servidor (`pvp:ruin:ready`). Mundo aberto no bucket 7777.
- **Avisos:** os do Clutch (`PVP.SendUI('notify')`, também os do `ox_inventory`, por `pvp:notify`), nunca o feed do GTA. Do GTA só a ajuda no canto (help text, `~INPUT_PICKUP~`) e os textos 3D.
- **Menus (`client/ruin_ui.lua`):** são os botões do painel do inventário (`openMenu` do ox): `Ruin.RegisterMenu`, `Ruin.ShowMenu` e `Ruin.Confirm`. `clear` mostra só o menu, com o jogo à vista (stand e tuning). Do ox_lib ficam as barras de progresso (as retas, `lib.progressBar`) e as caixas de escrever texto. **Os painéis da direita medem-se em linhas de slots** (`--cell`, `--half` = meia linha, `--cell-gap`): começam e acabam onde a grelha do jogador começa e acaba e o scroll anda de linha em linha, por isso nunca há uma opção cortada. Até 4 opções, uma linha cada; mais, meia linha. Os avisos de ajuda do GTA são só para NPCs e sítios; as ações (reparar, revistar, reviver, carregar, largar) não têm aviso.
- **Safe zones** (`Config.Ruin.SafeZones`, 15 com `SafeRadius` 100 m e `SafeHeight` 20 m para cima e para baixo): sem dano entre jogadores (`NetworkSetFriendlyFireOption(false)` e `weaponDamageEvent` cancelado no servidor) e 5 s invencível ao sair. A MAIN é um interior (hangar, IPL em `Config.Ruin.Interior`, carregado por `Ruin.LoadInterior`), não tem blip e só se sai pelo TELEPORTAR; as outras 14 estão no mapa. Cayo Perico só fica carregada com o jogador perto (`Ruin.IslandTick`).
- **NPCs:** as coordenadas estão em `SafeZones[].npcs[papel]`. MAIN: LOJA, LOJA VIP, BANCO, MARKETPLACE e CREW (a loja, o banco, o marketplace e o menu da crew), TELEPORTAR, LOBBY e a caixa dos stashes. Nas outras: GERAL (banco, loja, stashes e garagem), TELEPORTAR e LOBBY. O STAND está no MOTEL. A staff muda a posição com `/ruina npc <papel> [reset]` (`data/ruin_npcs.json`; só conta dentro da mesma safe zone). Ao criar um NPC e ao teleportar, a altura é acertada pelo chão do jogo (`Ruin.GroundZ`, até 2,5 m).
- **Banco (`server/ruin_bank.lua`):** saldo em `pvp_ruin.bank`, começa em `StartBank` (25 000). Não se perde ao morrer. Levanta-se e deposita-se no BANCO ou no GERAL; tirar é um UPDATE só com saldo. O dinheiro sujo (item `black_money`) não entra no banco. Outros ficheiros usam `Ruin.Bank.Get/Add/Take(identifier, n)` e, para cobrar dinheiro limpo, `Ruin.Bank.Pay(src, identifier, preço, nota)`: primeiro o da mão, o resto do banco, com devolução e registo nos movimentos (lojas, stand, aluguer e marketplace). O ecrã é o banco do `ox_inventory` (`openNpcBank`), que lê e mexe no saldo pelos exports `bank*` do pvp (só o ox os pode chamar); transfere-se e dá-se acesso pelo ID fixo, também com a pessoa offline (usar uma conta partilhada continua a pedir o dono online).
- **Inventário (`ox_inventory`, recurso à parte em `[standalone]`, ponte em `server/ruin_inv.lua`):** só funciona dentro da Ruína: o client liga-o ao entrar e desliga-o ao sair (`exports.ox_inventory:setActive`); fora daqui não abre, não dá nem tira armas e não mexe nas teclas. TAB abre o inventário, 5 por 4 (20 slots, `Grid.enabled = false`). O peso não conta: cada item tem um máximo por slot (`data/grid.lua`: armas 1, energético e kit médico 5, colete e acessórios 10, ligadura 20, carregador 25, drogas 100; dinheiro e coins sem limite). Atalhos 1–5 (com o rato sobre um item, a tecla 1 a 5 põe-no nesse atalho); o mesmo item pode estar em vários, e cada um guarda o slot e o nº de série. Só há 6 acessórios. Sacar e guardar a arma não tem animação (`inventory:weaponanims`, desligada em `init.lua`), e pôr acessórios ou carregadores não tem barra de progresso. Itens em `ox_inventory/data/items.lua`, armas em `data/weapons.lua`, grelha em `data/grid.lua`; imagens em WEBP (`web/images`). No pvp as armas são `weapon_pistol`, no ox `WEAPON_PISTOL` (a ponte converte).
- **Dinheiro:** é o item `money` do ox, ligado à conta `money` do ESX (`es_extended/server/classes/overrides/oxinventory.lua`). Como é um item, perde-se ao ser revistado. Na mão começa-se com 0. Kit inicial (`StartKit`: 5 Pistol .50 e 50 carregadores) uma vez por conta, marcado em `pvp_ruin_start.kit`.
- **Stashes:** três por jogador (`Config.Ruin.Stashes`: `ruina`, `ruina2` e `ruinapremios`, `<id>:<identifier>` no ox), iguais em todo o lado, na caixa da MAIN ou no GERAL (o servidor confirma a distância e o dono). `Ruin.Inv.Reward` põe no das recompensas o que não couber no inventário.
- **Contentor protegido:** já não existe. Quem ainda tiver o item antigo recebe o conteúdo no Stash 1 ao entrar, e só depois sai o item (`moveContainer`); a definição fica em `data/items.lua` para isso.
- **Lojas (`Config.Ruin.Shops`, `server/ruin_shop.lua`):** são lojas do `ox_inventory` (`RegisterShop`): `loja` (dinheiro da mão e, no que faltar, do banco; LOJA e GERAL) e `vip` (Coins, com `Ruin.Server.chargeCoins`). Os hooks `openShop` e `buyItem` confirmam o NPC e cobram (`hookPays`); se a compra falhar depois, `ox_inventory:buyFailed` devolve tudo.
- **Munição e desgaste:** as armas gastam balas e durabilidade (0,075 por bala; a 0 fica trancada). O item `clip` serve em todas as armas e dá 25 balas, até 250 por arma (`Ammo` em `ox_inventory/data/grid.lua`); mete-se com o atalho ou com o R quando a arma não tem reserva.
- **Consumíveis (`ox_inventory/data/items.lua`):** colete 8 s (100), ligadura 3 s (+1/8 da vida), kit médico 3 s (vida cheia), energético 3 s (corrida ×1,3 durante 30 s, em `client/ruin.lua`). Usam-se a andar e cancelam-se. Já não há F1/F2 grátis nem colete ao renascer.
- **Trabalhos no mapa (`Config.Ruin.Work`, `server/ruin_work.lua`, `client/ruin_work.lua`):** farms (E começa, X para), venda de droga, AFK Farm (banco), lavagem (rende sempre `Wash.Rate`, 75%), fabrico e venda de armas. O client só pede; o servidor conta o tempo e vê a cada segundo se o jogador está vivo, a pé e a menos de `WorkLeave` metros, e só no fim da volta troca os itens. A venda de armas dá metade do preço da loja ou do fabrico, em dinheiro sujo (`black_money`). O fabrico é uma bancada do `ox_inventory` (`RegisterCraftingBench`, `Ruin.CraftBench`): o dinheiro da mão é o ingrediente e só sai no fim da barra. O que não couber vai para o stash de recompensas.
- **No chão (`client/ruin_body.lua`, `server/ruin_body.lua`):** o ped de quem morre fora de uma safe zone volta a ter vida 101 e fica deitado e invencível (assim pode ser carregado), mas `st.dead` continua verdadeiro no servidor até renascer. Ao pé do corpo: E revistar, G reviver (10 s, levanta-se ali), H carregar (X larga); também `/revistar`, `/reviver` e `/carregar`. **Anti tank (`client/ruin_antitank.lua`, `Config.Ruin.AntiTank`):** um tiro na cabeça mata logo e tira o colete, com qualquer arma e a qualquer distância, menos em safe zones, em invencíveis e entre a squad. Quem matou e com que tiro decide-se em `killerOf` (`server/ruin.lua`), pelo último tiro de cada atacante. O boneco mexe-se como nas partidas (sem ragdoll nem coronhadas, stamina infinita). As kills do mês ficam em `pvp_ruin_month`; o killfeed vê-se a 500 m e o `/mortes` mostra os últimos 5. Sair do jogo fora de uma safe zone deixa o inventário numa mala (menos `KeepOnQuit`), e só se volta ao lobby numa safe zone. Dano por arma em `WeaponDamage`.
- **Zonas (`server/ruin_zones.lua`, `client/ruin_zones.lua`, `Config.Ruin.Zones`):** a vermelha e a azul mudam de sítio a cada 15 min (com menos de 60 jogadores só há uma). Cada kill lá dentro dá $1 000 sujos e quem matou mais ganha o prémio na mudança. Na azul só vale a Pistol .50 (o servidor anula o dano das outras), não se revista nem carrega, e fica-se 5 s no chão.
- **Crews (`server/ruin.lua`, `server/ruin_crew.lua`, `client/ruin_crew.lua`):** até `CrewMax` (25) membros; cargos Recruta (-1, quem acaba de entrar), Membro, Sub-Líder e Líder. Dois stashes no ox sem dono (`ruinacrew-<id>`, de Membro para cima, e `ruinacrewlider-<id>`, de Sub-Líder para cima), abertos no menu da crew; `Ruin.Crew.CanStash` decide em cada abertura e em cada item mexido, e tudo fica em `pvp_ruin_crew_log`. Uma crew só se desfaz com os dois vazios. Roupas da crew em `pvp_ruin_crew_clothes` (só mudam a roupa dentro da Ruína), kills e mortes por mês em `pvp_ruin_crew_month`.
- **Dominações (`server/ruin_doms.lua`, `client/ruin_doms.lua`, `Config.Ruin.Domination`):** de crews, uma de cada vez e só no horário: a cada 5 s a crew com mais vivos lá dentro (mínimo 4, sem empate) sobe 1%, e a que lidera recebe um prémio por minuto no stash da liderança; aos 100% acaba e abre outra. Solo: um sítio por cada 50 jogadores, um dono de cada vez, prémio a cada 30 s até sair ou morrer. Para testar com pouca gente: `/ruina dominar crew`, `solo` ou `parar`.
- **Cabeça a prémio (`server/ruin_bounty.lua`, `client/ruin_bounty.lua`, `Config.Ruin.Bounty`):** 5 kills seguidas sem morrer (as da mesma crew não contam) põem o jogador a prémio: $25 000 sujos, mais $10 000 por kill até $150 000. Todos são avisados e veem um ponto vermelho no mapa, atualizado a cada 10 s e escondido nas safe zones. Quem o deita abaixo (`died` em `server/ruin.lua`, o mesmo atirador do killfeed) recebe o prémio na mão, menos se for da squad dele. Mais de 3 min seguidos numa safe zone: perde a marca. 15 min marcado: recebe metade. Está tudo em `st.bounty`, por isso sair acaba com a marca. Staff: `/ruina premio <id> [parar]`.
- **Territórios (`server/ruin_territory.lua`, `client/ruin_territory.lua`, `Config.Ruin.Territory`):** ganhar uma dominação de crews num sítio sem dono dá o sítio à crew (até 3; `pvp_ruin_territories`, `crew_id` 0 = sem dono). Cada um rende $50 000 sujos por dia, às 00:00 do servidor, para o stash da crew e fica no registo; com o stash cheio tenta outra vez a cada minuto. As dominações escolhem primeiro os sítios sem dono. Um sítio com dono só muda numa guerra (`pvp_ruin_wars`), declarada pelo líder ou sub-líder no menu da crew por $100 000: começa às 21:00 com pelo menos 3 h de aviso, uma por dia por crew e por território, e dura 15 min com as regras das dominações (`D.StartWar` em `server/ruin_doms.lua`). Ganha quem chega aos 100% ou lidera no fim; um lado que em 5 min nunca teve 4 vivos lá dentro conta como não ter aparecido. Se o servidor estiver desligado à hora, a guerra é cancelada e o dinheiro volta ao banco de quem a pagou. Staff: `/ruina territorio listar | limpar <sítio> | dar <sítio> <crew> | guerra <sítio> <crew> | pagar` (na guerra de teste basta 1 vivo e a espera é de 1 min).
- **Malas no chão:** são as do ox; o que se larga desaparece ao fim de `DropSeconds`. Só se veem na Ruína (state `instance`).
- **Morte** (`client/ruin_body.lua`): quem morre fora de uma safe zone fica no chão `DownSeconds` (30 s) com um texto a contar, sem câmara da morte, e depois carrega no E para renascer na safe zone mais perto (sozinho ao fim de `DownMaxSeconds`). Enquanto está no chão (state bag `ruinDown`), outro jogador fora de uma safe zone e fora de um carro carrega no E a `RobRange` do corpo, espera a barra de `RobSeconds` (o servidor confirma o tempo, a distância e que o alvo continua no chão) e abre o inventário dele no ox: dá para tirar, pôr e trocar, enquanto ele estiver no chão e perto (`onSwap`, com registo na consola). O que ninguém roubou fica com ele. Sair do jogo no chão ou em combate deixa o inventário numa mala no chão (`BagSeconds`). Na safe zone renasce ao fim de `RespawnSeconds`.
- **Teclas:** TAB inventário, 1–5 atalhos, Ctrl agachar (`client/crouch.lua`, como no resto do servidor; sem o modo furtivo do GTA), E NPC/stash/revistar/renascer, J menu da squad (com a crew), U trancar o carro, K mala do carro ou, longe de um carro, o menu da squad, G reviver um corpo ou, sem corpo ao pé, reparar o carro, F1 menu rápido, Z menu radial do ox_lib (rádio, squad, coins, saldo, prémio diário, estatísticas, marcar, crew e marketplace), B marcar para a squad (muda-se nas teclas do FiveM), X ao pé do GERAL tira o último carro (`pvp_ruin.last_car`), T chat, F9 menu da staff. Não se agacha caído, a carregar ou a ser carregado, em noclip, num veículo ou com um ecrã aberto. O `/lobby` não tira da Ruína: sai-se pelo NPC LOBBY.
- **Carros (garagem e stand, `server/ruin_cars.lua` e `client/ruin_cars.lua`):** os carros não são itens. Compram-se no NPC STAND do MOTEL (categoria, carro, comprar ou test drive, sentado no carro em pré-visualização; test drive de `Stand.TestSeconds` num bucket só do jogador, 30000 + id, invencível) a dinheiro (mão e, no que faltar, banco) ou VIP a Coins (UPDATE só com saldo, registo no `pvp_coin_log`, devolve se a gravação falhar). Ficam em `pvp_ruin_vehicles` (id, identifier, plate única, model, props, alias, favorite) e nunca se perdem: no NPC GERAL tira-se de graça (apaga o que estiver no mundo com a mesma matrícula e cria-o na estrada mais perto do NPC), mais os grátis Revolter e BF400. As 35 garagens de aluguer do mapa (`Ruin.Rentals`: 10 pela cidade, Sandy e Paleto e 25 ao pé de cada farm, venda, fabrico, lavagem, zona ou dominação que não tinha uma perto, sempre fora das áreas de combate das zonas e dominações, confirmado por um auto-teste em `shared/ruin.lua`; um auto-teste exige uma a menos de 250 m de cada sítio) fazem o mesmo, mas o Revolter e o BF400 custam `RentPrice` fora das safe zones (da mão e, no que faltar, do banco; só se paga quando o carro chega ao servidor). O servidor valida Ruína, safe zone, distância ao NPC, cooldowns e uma compra de cada vez. Ao sair da Ruína os carros saem do mundo. Só carros do GTA normal do build 3258; o client esconde no stand os modelos que o jogo não tenha (`IsModelInCdimage`).
- **Carros no mundo (`server/ruin_vehicles.lua`, `client/ruin_vehicles.lua`, `Config.Ruin.Vehicles` e `Tuning`):** só contam os tirados numa garagem (`Ruin.Vehicles.Add`). U tranca e destranca (quem tirou o carro tem as chaves; quem está ao volante sem elas fica com elas). K abre a mala de um carro destrancado: a dos comprados é o stash `ruinamala-<id>` e fica gravada, a dos grátis e alugados é temporária e vai-se com o carro. G repara um carro estragado em 3 s, de graça. `/tunning` (ou `/tuning`) no próprio carro, ao volante: grátis, com pré-visualização, e o servidor só grava o que existe em `Tuning`. Um carro vazio desaparece ao fim de 20 s (farms 15, zona vermelha 10, azul 5, dominação de crews logo) ou assim que o último ocupante se afasta 7,5 m, menos enquanto alguém tem a mala aberta ou o repara.
- **Recompensas (`server/ruin_rewards.lua`):** salário no banco a cada `Salary.Minutes` (30) na Ruína: 500 mais o do melhor VIP. `/daily`: um prémio por dia do calendário (`Daily.Normal` e `Daily.Vip`), em `pvp_ruin_daily`. Códigos de uso único: `/gencode <item ou banco> <quantidade>` (consola ou admin) e `/resgatar <código>`, em `pvp_ruin_codes`; o código marca-se como usado antes de dar e volta atrás se nada couber.
- **Tops, ajuda e parados (`server/ruin_social.lua`, `client/ruin_menu.lua`):** F1 abre o menu rápido. `/top` (jogadores e crews, do mês e total, lido no máximo 1x por minuto), `/stats`, `/fps on|off` (o Boost FPS das Definições), `/copiarpreset <id>` (roupa de um colega da squad ou da crew, até sair da Ruína). Ajuda: `/report <motivo>` e `/cancelar`; a staff entra em serviço com `/modostaff` numa safe zone e usa `/reports`, `/atender [id]` (vai ter com o jogador) e `/terminar` (volta onde estava). Os pedidos são só em memória. Quem fica parado `IdleSeconds` (180) numa safe zone, menos na MAIN, volta ao lobby.
- **Veículos:** na Ruína não se dispara de dentro de veículos, nem as armas dos veículos (mísseis e metralhadoras da Oppressor, etc.): o client desliga os controlos e o drive-by, e o servidor cancela o dano de quem está num veículo (menos atropelar e embater), os projéteis e as explosões dele.
- **Blips:** cada tipo tem um só nome no mapa (Safe zone, Fabrico de armas, Aluguer de carros...), sem o nome do sítio.
- **Chat (T):** é o recurso `chat` do FiveM, em `citizen/system_resources/chat` (vem com o servidor, não está no git; `resources_useSystemChat`), só dentro da Ruína: o hook em `server/ruin.lua` só deixa falar e receber quem lá está (200 caracteres, 800 ms entre mensagens, etiqueta STAFF). `/id` mostra o ID fixo em todo o lado. Na Ruína só se escreve e só se mostra o ID fixo (`Ruin.Target` em `server/ruin.lua` converte-o; os comandos `/giveitem`, `/viewinv`… do `ox_inventory` usam o export `sourceFromPid`). O T do chat do FiveM fica desligado no lobby, no veto e nas partidas.
- **Marketplace (`client/ruin_market.lua`, painel do `ox_inventory`; NPC ou radial):** uma oferta = 1 unidade, só armas, até `MarketMaxOffers` (15) por vender, com os acessórios e a durabilidade à vista (coluna `metadata`). Paga-se com a mão e, no que faltar, o banco. A venda fica `sold` até o vendedor resgatar o dinheiro, que vai para o banco. As linhas mudam de `state` (`open`, `sold`, `claimed`, `cancelled`) e nunca se apagam.
- **Squads:** são os grupos do lobby (`Party.Do` e `Party.PendingInvites` em `server/party.lua`), até 4 na Ruína. Lá convida-se, entra-se e sai-se a meio do jogo; quem volta ao lobby sai da squad se ficarem outros a jogar. Na mesma squad não há dano; há nomes e vida por cima, blips, HUD à esquerda e marcador no Q.
- **Anti-batota:** as explosões (menos as invisíveis) e os projéteis de quem está na Ruína passam, por causa do RPG, do lança-mísseis e dos veículos com mísseis.
- **Tabelas:** `pvp_ruin` (só se usam `kills`, `deaths`, `name` e `bank`; as colunas do inventário antigo, `money`, `bag`, `pocket`, `stash`, `shortcuts` e `v2_backup`, ficam guardadas e já não se leem), `pvp_ruin_start` (quem já entrou no inventário novo e quem já recebeu o kit) e `pvp_ruin_market` (colunas `state`, `buyer` e `ox`; as ofertas antigas, `ox` = 0, ficam guardadas e não aparecem). O ox grava o inventário em `users.inventory` e os stashes na tabela `ox_inventory`. As colunas novas são criadas com verificação em `information_schema`.
- **Staff (F9 ou `/ruina`):** menu com a lista dos jogadores da Ruína (ID, zona, dinheiro), noclip (Espaço sobe, Ctrl desce, Shift mais rápido), ir para o ponto do mapa, ir ter, trazer, spectate (Backspace sai), curar, reviver, dar/tirar dinheiro e itens, abrir o inventário do jogador (tirar e pôr itens, tudo registado) e mandar para o lobby. Comandos: `/ruina noclip | tpm | tp <id> | bring <id> | spec [id] | heal <id> | revive <id> | lobby <id> | givemoney <id> <valor> | giveitem <id> <item> [n] | takeitem <id> <item> [n] | inv <id> | npc <papel> [reset]`. Tudo validado no servidor (`Admin.IsMod`); a staff em noclip ou spectate fica invisível e sem dano.
- **Discord (só cargos de `Config.Screens.Roles`):** `/ruina jogadores | points | item | curar | reviver | lobby | inventario` (exports `ruinPlayers`, `ruinItems`, `ruinStaff`) e `/staff aviso | kick` (exports `staffWarn`, `staffKick` em `server/admin.lua`). Respostas só para quem usou o comando; os jogadores escolhem-se pelo ID com sugestões.
- **Idiomas:** os textos do Lua estão em `Lang.en` (`shared/lang.lua`, secção Ruína) e os da NUI em `web/src/i18n.ts`.
- **Pré-visualização dos ecrãs:** `npm run dev` em `web/` e abrir `http://localhost:5173/?ruina` (`RuinPreview.tsx`, só em modo dev; não entra no build).

---

## 24. Torneio oficial 2v2 (`server/tournament.lua`, `/torneio` no Discord, aba Torneio)

- **Inscrições:** os jogadores pedem por ticket no Discord e a staff regista a equipa com `/torneio`. Só cargos de `Config.Screens.Roles`; respostas só para quem usou o comando; sugestões (autocompletar) de equipas e partidas.
- **Tabelas** (criadas no arranque por `server/tournament.lua`, **sem chaves estrangeiras**): `pvp_tournaments` (nome, formato, estado `inscricoes`/`a_decorrer`/`terminado`, data_inicio, rondas, mensagem_discord), `pvp_tournament_teams` (nome, discord1, discord2, nome1/nome2 = nome no Discord, seed), `pvp_tournament_matches` (ronda, posicao, terceiro_lugar, equipa_a/b, vencedor, pontos_a/b, estado `pendente`/`pronto`/`a_jogar`/`terminado`/`bye`). Só há um torneio aberto de cada vez; a aba mostra o mais recente.
- **Bracket:** eliminação simples, sorteio aleatório (seed = ordem do sorteio), byes até à potência de 2 seguinte (distribuídos pela ordem de seeds 1×último, nunca dois byes juntos), mais o jogo do 3.º lugar entre os vencidos das meias. `Tournament.Resolve` (puro, com asserts) põe cada vencedor no jogo seguinte e faz passar os byes. Corrigir um resultado só dá enquanto o jogo seguinte não foi jogado.
- **Comandos:**
  - `/torneio criar nome:<texto> data:<21/12 18h | 21/12/2026 18:00 | 2026-12-21 18:00>`
  - `/torneio equipa registar nome:<texto> jogador1:@membro jogador2:@membro` (nome único; o mesmo jogador não pode estar em duas equipas; só com inscrições abertas)
  - `/torneio equipa remover equipa:<equipa>` (só antes do bracket)
  - `/torneio equipa editar equipa:<equipa> [sair:@membro entrar:@membro] [nome:<texto>]`
  - `/torneio equipas` · `/torneio brackets gerar confirmar:True` (fecha as inscrições; sem `confirmar:True` só avisa e não gera) · `/torneio brackets ver`
  - `/torneio brackets reabrir [forcar:True]`: apaga as partidas do torneio aberto e volta a `inscricoes` (rondas = 0, seed = NULL, `gerado_por` = NULL). **Nunca mexe nas equipas.** Recusa se houver uma partida a decorrer; se já houver partidas com resultado (sem contar byes) só com `forcar:True`. Na consola do servidor: `pvptorneio reabrir [forcar]` (o mesmo) e `pvptorneio recarregar` (só relê a BD: `Tournament.Reload` + avisa os clientes). Os dois são só consola.
  - Quem gerou o bracket fica em `pvp_tournaments.gerado_por` (coluna criada no arranque com `ALTER TABLE ... ADD COLUMN IF NOT EXISTS`) e aparece no `/torneio brackets ver`, `/torneio equipas` e na mensagem do canal ("Bracket gerado por …"). No log: `[pvp] torneio (<quem>, Discord): generate`.
  - `/torneio resultado partida:<Pn> vencedor:<equipa> [pontos:13-7]` (o do vencedor primeiro)
  - `/torneio terminar [forcar:True]` (pódio; `forcar` fecha sem final jogada)
  - `/torneio partida iniciar partida:<Pn>`: os 4 jogadores (ligados pelo `discord:` do FiveM, livres no lobby) recebem a partida 2v2 normal (aceitar → veto → jogo). Usa `Matches.Create(..., { tournament = { matchId, teamOf } })`: se alguém recusar não volta ninguém à fila; no fim o vencedor e os pontos gravam-se sozinhos (`Tournament.OnGameFinished`, chamado em `finishGame`). **Partidas de torneio não mexem no MMR** (linha "Partida de torneio (sem MMR)"); contam vitórias/derrotas e o resto como uma partida normal. Se a partida for cancelada antes do fim, volta a `pronto`.
- **Modo torneio (regras das partidas, pedido do Antonio 20/12):** `shared/tournament_rules.lua` (`TournamentRules`, funções puras com autoverificações no arranque). `server/game.lua` usa-as quando `match.tournament` existe (`game.rules`); as partidas normais não mudam. 2v2, veto de mapas igual ao habitual.
  - **Rondas:** 5 de cada lado (10 regulamentares), troca de lados antes da ronda 6; ganha quem chegar a **6**. Com **5-5** há **prolongamento**: a ronda 11 mantém os lados da 2.ª metade e a partir da 12 os lados trocam antes de cada ronda (cada equipa defende uma e ataca a seguinte). Ganha quem vencer **2 rondas de prolongamento seguidas, quaisquer** (Antonio 20/12 23:50): A, B, B → B ganha; A, B, A, B → continua; sem limite. A sequência fica em `game.otStreak` (por lado, troca com as equipas em `Game.SwapSides`, como o score; `TR.UpdateStreak`/`TR.Winner`). MATCHPOINT no prolongamento = quem ganhou a ronda anterior. Placar: "Prolongamento · ronda N".
  - **Armas (sem fase de compra nem dinheiro):** rondas **1 e 6 só Pistola .50** (+ faca), sem menu. Nas outras (prolongamento incluído) cada jogador escolhe a arma principal entre Carabina Especial, Bullpup, Carabina Especial MK2, Bullpup MK2 e Espingarda Avançada (`TR.Weapons`); a escolha (`pl.choice`) fica para as rondas seguintes até ele trocar; quem nunca escolheu leva a Carabina Especial (`TR.DefaultWeapon`). A .50 vem sempre como secundária. Escolhe-se pelo mesmo callback da compra (`pvp:game:buy`, só armas de `TR.Weapons`, recusa itens e rondas de .50; `pvp:game:sell` recusa sempre). Preparação: 12 s nas rondas com escolha (`TR.PrepTime`), `BuyTime` nas de .50.
  - **Equipamento:** reposto no início de cada ronda (`TR.Loadout`): colete e medkit **infinitos** (usar não gasta: `TR.Infinite`, ∞ no HUD), **2 adrenalinas** (os energéticos). O colete vestido no spawn (`SpawnArmour`) continua.
  - **Menu de armas** (`web/src/components/TournamentMenu.tsx`): abre sozinho no início das rondas com escolha; **TAB** (a tecla da tabela; `Game.TournamentPick` em `client/settings.lua`), a tecla do menu de compra (B) ou **Esc** abrem e fecham, e o menu diz isso em grande. Mostra a ronda, MATCHPOINT, as 5 armas e o equipamento. Na preparação com escolha o TAB não mostra a tabela (mostra durante a ronda).
  - **Placar:** por baixo do marcador "Ronda N / 10" ou "Prolongamento B · ronda X de 2", etiqueta **Só .50** nas rondas de pistola e **MATCHPOINT** (vermelho = a minha equipa, azul = adversários) sempre que uma equipa ganha a partida se vencer esta ronda (`TR.MatchPoint`; no prolongamento, na 2.ª ronda do bloco para quem ganhou a 1.ª). No início da ronda, faixa grande: MATCHPOINT / Só Pistola .50 / Prolongamento / Troca de lados. Estado: `state.tournament = TR.Info(...)`.
  - **Caster:** `spectatorState(game).rules` → `AdminSpectate` mostra a ronda no mesmo formato, "Só .50" e "MATCHPOINT · <equipa>".
  - **Roupa (Antonio, 21/12 03:27):** nas partidas do torneio e no teste todos vestem a roupa por defeito do servidor (`Config.Clothing.Default`: m casaco 38 / calças 1 / ténis 1; f 75 / 3 / 3), sem acessórios, com o **casaco na cor 0** para a equipa que começa a **atacar** e na **cor 1** para a que começa a **defender**. A cor fica com a equipa (só se veste no início, em `Game.Start`; trocar de lado não a muda). O corpo do jogador (sexo, cara, cabelo, barba) fica. `Clothing.TournamentOutfit` (`shared/clothing.lua`, testada). Fora da partida volta a roupa dele (o lobby, o FFA e a Ruína vestem a própria). O client avisa na consola F8 se esse casaco não tiver a cor 1 no modelo (`GetNumberOfPedTextureVariations`): não deu para confirmar sem o jogo.
  - **Resultado:** `Tournament.OnGameFinished` grava as rondas ganhas de cada equipa (prolongamento incluído, ex.: 7-6).
  - **Placar ao vivo no bracket:** a cada ronda que começa ou acaba (`roundUpdate` em `server/game.lua`, com pcall) o servidor chama `Tournament.OnRoundUpdate`: guarda `liveScore[partida] = { a, b, round, overtime, otRound }` (rondas ganhas de cada equipa do bracket, por `Tournament.TeamScore`: o score por lado acompanha a equipa nas trocas) e manda `pvp:tournament:live` (só o cartão ao vivo, sem recarregar o bracket) → NUI `tournament:live`. `liveView()` leva o placar, por isso quem abre a aba a meio também o vê. Na aba: a faixa "Ao vivo" e o cartão da partida no bracket mostram o placar (a vermelho, com animação) e "Ronda N" / "Prolongamento · ronda N". **Casters e staff** (`canWatch`) clicam no cartão ao vivo para assistir (o mesmo que `/assistir`; cursor, realce e "Clicar para assistir"); para os outros não é clicável. No fim grava o resultado final como antes. **Discord:** a mensagem do bracket no canal (`pvp_torneio_canal`) mostra o placar e a ronda no campo 🔴 Ao vivo e é editada a cada ronda e no fim da partida, no máximo 1 vez a cada 20 s (`on('pvp:tournament:channel')` em `server/discord_bot.js`, a última atualização fica marcada). O teste 1v1 não entra no bracket nem no placar. Pré-visualização: aba Torneio no `npm run dev` (a P5 ganha uma ronda a cada 5 s).
  - **Estatísticas (só staff; Antonio, 21/12 16:18):** cada partida do bracket que acaba no jogo grava uma linha por jogador em `pvp_tournament_stats` (torneio_id, partida_id, identifier, nome, equipa_id, kills, deaths, assists, headshots, damage, mvp, ganhou; UNIQUE partida_id+identifier com upsert: rejogar substitui; sem FKs; criada no arranque). Os testes não gravam. `Tournament.StatsSummary` (pura, testada): por jogador partidas, vitórias, K, D, K/D (kills/max(1, mortes), 2 casas), A, HS, % HS, dano total e médio, MVPs; tops (5) de kills, K/D (mín. 2 partidas, 1 se ninguém tiver 2), headshots, % HS (mín. 10 kills), dano e MVPs; por equipa kills e K/D. Ver: **Discord** `/torneio estatisticas [membro:@x] [jogador:nome]` (staff, efémera; com jogador mostra o detalhe dele), **aba Torneio → Estatísticas** (só aparece com `canStats` = `Admin.IsMod`; o callback `pvp:tournament:stats` volta a confirmar staff): destaques no topo e tabela ordenável por coluna (`web/src/components/TournamentStats.tsx`; no browser `?stats=1`), e **consola** `pvptorneio stats`.
  - **Teste do modo torneio (1v1):** `/torneio teste jogador1:@a jogador2:@b [rondas:1-5]` (Discord, staff) ou `/torneioteste <ID fixo 1> <ID fixo 2> [rondas]` no jogo (`Admin.IsMod`) ou na consola. Partida 1v1 normal (aceitar → veto de mapas habitual → jogo) com **todas** as regras do modo torneio (`match.tournament = { test = true, teamOf, names, rules = TournamentRules.New(n) }`; `rondas:n` = n de cada lado, .50 nas rondas 1 e n+1, ganha a n+1, prolongamento igual; sem `rondas` = 5). Loadout do torneio, menu de armas, MATCHPOINT e espectador iguais. **Fora do torneio real:** não grava nada em `pvp_tournament_matches`, **não conta** para a regra "uma partida de cada vez" (nem é bloqueado por ela), não aparece no "Ao vivo" e os casters não entram sozinhos; casters e staff entram com `/assistir` (`Tournament.Watch` cai no teste quando não há partida real). Sem MMR, como as do torneio. Só um teste de cada vez. Os dois jogadores têm de estar ligados e livres no lobby.
  - **Loadout do torneio** (sub-aba **Loadout** da aba Torneio; `server/tournament_loadout.lua`, `LoadoutPage` com `tournament`): réplica do Loadout só com a .50 e as 5 armas do torneio, **tudo desbloqueado** (todos os acessórios de `shared/loadout.lua` e todas as skins da loja dessas armas, sem nível nem compra). Guardado à parte em `pvp_tournament_loadouts` (identifier PK, data JSON; criada no arranque, sem FKs): **não mexe** em `pvp_attachments`, `pvp_equipped` nem no inventário e não dá itens. Callbacks `pvp:tournament:loadout:get|attach|skin` (NUI `tournament:loadoutGet|Attach|Skin`); o servidor só aceita armas do torneio e skins/acessórios dessa arma que existem na config (`TL.Valid`, `TL.Sanitize` ao ler). Só se aplica nas partidas do torneio: em `Game.Start` `TournamentLoadout.Prepare` carrega-o e põe as skins do torneio no state bag `pvpSkins`; `giveWeapons` usa `TournamentLoadout.Components`; no fim/cancelamento `TournamentLoadout.Restore` volta às skins normais. Na sub-aba o cartão fica transparente para se ver a arma (clone no mundo).
  - **Pré-visualização:** `npm run dev` com `?jogo=torneio&ronda=10&pontos=5-4&fase=buy|live&menu=0` (prolongamento: `&ronda=13&pontos=6-6&seguida=attackers`); caster: `?espectar=1`; Loadout: aba Torneio → Loadout. Prints em `D:\pvp\_capturas\torneio\regras\`.
- **Várias partidas ao mesmo tempo** (Antonio, 21/12 01:25; antes era "uma de cada vez"): `live` tem todas; `liveViews()` vai para a aba (`lives`, uma faixa "Ao vivo" por partida, placar em cada cartão do bracket) e para o Discord (campo 🔴 Ao vivo com todas). `pvp:tournament:watch` aceita `{ match }` (clique no cartão / botão Assistir dessa partida); `/assistir` sem partida escolhe a primeira que já começou. Ao arrancar o pvp, uma partida que ficou `a_jogar` (restart a meio) volta a `pronto`.
- **Fuso horário da hora do torneio (21/12):** a VPS está em CET (Berlim) e `data_inicio` era lida como hora local da VPS: "18:00" = 17:00 de Lisboa. `Tournament.StartTs` (testada) lê a hora no fuso do convar `pvp_torneio_utc` (horas de diferença para UTC da hora escrita pela staff; Lisboa = 0 no inverno, 1 no verão). **Sem o convar fica como antes** (hora local da VPS). Para o ligar: `set pvp_torneio_utc 0` na config da VPS e a `data_inicio` na hora de Lisboa (se tiver sido adiantada uma hora na base de dados como remendo, repor antes do restart).
- **Bracket v2 (21/12, Antonio):** cartões compactos de 2 linhas (o `Pn` e o "● Ronda N" por cima do cartão), vencedor a branco com barra verde, vencido esbatido, equipa do jogador a amarelo, conectores finos, jogo ao vivo com um só indicador vermelho, "Clicar para assistir" só para casters/staff, e os byes numa linha discreta ("Passa direto"). Cabeçalhos das rondas fixos ao fazer scroll. Pré-visualização: `?torneio=grande` (24 equipas, 8 byes; `&caster=1` mostra o clique para assistir).
- **Mudar o nome da equipa (os próprios membros):** lápis no bloco "A tua equipa" (aba Torneio). Callback `pvp:tournament:rename`: só um dos 2 jogadores da equipa (pelo Discord ligado à FiveM), 3–24 caracteres (`Tournament.CleanName`), sem repetir outra equipa (sem contar maiúsculas nem espaços, `Tournament.NameKey`), 60 s entre mudanças por equipa, nunca com uma partida dela `a_jogar` (`Tournament.CheckRename`, pura, autoverificação só avisa). Grava em `pvp_tournament_teams`, atualiza os nomes das partidas a aceitar/no veto, o bracket (`changed`) e o Discord; log "mudou o nome da equipa X para Y". A staff continua com `/torneio equipa editar`.
- **Fila "Torneio" (aba Jogar):** modo "Torneio" na lista de modos (`web/src/components/TournamentQueue.tsx`; aparece enquanto há um torneio aberto). Fila própria em `server/matchmaking.lua` (key `torneio`, fora de `Config.Modes` e do Matchmaker; `entry.team` = equipa). Só entra o grupo **exatamente** com os 2 jogadores da equipa, o líder carrega (`Tournament.QueueCheck`: "Junta-te ao teu colega X no mesmo grupo", colega desligado, grupo com mais gente, equipa já eliminada). Antes da hora (`data_inicio`) fica à espera e o painel diz "O torneio começa às HH:MM · faltam X". A partir da hora, com o bracket gerado, `Tournament.QueueTick` (a cada 3 s, com pcall) usa `Tournament.Plan` (pura): uma partida `pronto` com as duas equipas na fila arranca sozinha (`Matches.Create(..., { tournament = { ..., auto = true } })`: aceitar → veto habitual → regras do modo torneio → resultado no bracket). Emparelha **só pelo bracket**. Se à hora o bracket não estiver gerado, não gera sozinho: a fila espera e há um aviso (log + mensagem no canal do torneio).
  - Partida automática que não arranca (alguém recusa / não aceita): quem aceitou com o grupo todo volta à fila no mesmo lugar (caminho normal de `cancelAccept`; as lançadas pela staff e os testes continuam sem voltar), a partida volta a `pronto` e as equipas têm mais 5 min de prazo (`Tournament.Grace`). Depois de ganhar, a equipa volta a entrar na fila para o jogo seguinte (aviso no ecrã).
- **Faltas (15 min):** `DQ_MINUTES`. Prazo = 15 min depois do momento em que a partida podia começar: na 1.ª ronda a hora do torneio; **nas rondas seguintes o momento em que a partida ficou `pronto`** (decisão do coordenador; coluna `pronto_em`, gravada no 1.º ciclo depois da hora e que sobrevive a restarts; volta a NULL se um resultado corrigido mudar as equipas). Sair da fila / desligar tira a equipa da fila mas **não reinicia** o relógio. No fim do prazo: falta uma equipa → desclassificada e o adversário passa (resultado sem pontos, coluna `desclassificado` = `a`/`b`); faltam as duas → as duas desclassificadas (`ab`, sem vencedor) e o jogo seguinte dá bye ao outro (`Tournament.Resolve`). Avisos no ecrã de 60 em 60 s à equipa em falta ("tem X min para entrar na fila") e à que espera ("o adversário tem X min"); no painel da fila também. A cada desclassificação: log, aviso no ecrã, mensagem no canal do torneio (`pvp:tournament:notice`) e o bracket atualizado. No bracket aparece "Faltou" ao lado da equipa.
  - Staff: `/torneio desclassificar partida:<Pn> quem:<equipa | ambas>` (só partidas `pronto`). **Anular** uma desclassificação: `/torneio resultado` nessa partida (grava o resultado e apaga a falta) enquanto o jogo seguinte não começou.
  - `/torneio partida iniciar` (manual) e `/torneio teste` continuam.
- **Casters (quem faz a live) e staff a assistir:** tabela `pvp_tournament_casters` (discord PK, nome; sem FKs; vale para todos os torneios; sem limite — o máximo de 5 foi retirado a 21/12). `/torneio caster adicionar membro:@x` · `remover` · `lista`. O caster é reconhecido pelo `discord:` do FiveM (tem de ter o Discord ligado). Quando uma partida do torneio arranca (`Game.Start` → `Tournament.OnGameStarted`), cada caster ligado e livre no lobby (não na fila, noutra partida, na Ruína ou no FFA) entra a assistir com `Game.Spectate` (o mesmo espectador da aba Admin). Um caster que joga essa partida fica de fora sozinho (já está em `playerGame`). Quem entrar depois (ou a staff, `Admin.IsMod`) usa `/assistir` no jogo ou o botão **Assistir** da faixa "Ao vivo" na aba Torneio (callback `pvp:tournament:watch`; só quando a partida já começou).
  - Quem assiste: no bucket da partida, invisível, sem colisão, congelado, invencível, sem armas, microfone cortado; não está em `game.players`, por isso não conta para equipas, mortes, fim de ronda nem estatísticas. O anti-batota ignora-o explicitamente (`Game.IsSpectating` em `Anticheat.Detect` e no ciclo do lobby). Sai no fim da partida, se for cancelada (volta ao lobby) ou com Backspace; se desligar, `Game.OnPlayerDropped` limpa.
  - **Sem `NetworkSetInSpectatorMode`** (21/12, um caster crashou com ecrã preto ao fazer `/assistir`): o modo espectador nativo preso a um PED remoto crasha o GTA quando esse PED desaparece do cliente (o resync de cada ronda tira os jogadores do bucket 300 ms; trocas de lado, mortes, fim da partida). A câmara é sempre a nossa (órbita/livre); o PED de quem assiste vai escondido 8 m por baixo do observado (o OneSync continua a enviá-lo) e o mapa carrega com `SetFocusPosAndVel` nesse ponto (nunca foco numa entidade). Ao entrar e ao sair faz `DoScreenFadeIn` se o ecrã estiver preto e `ClearFocus` ao sair; um segundo `pvp:admin:spectate` enquanto já assiste é ignorado.
  - **Uma só câmara** (21/12, a câmara livre F e o Q/E ainda crashavam): criada uma vez ao entrar (`ensureCam`, `RenderScriptCams` sem transição) e destruída só ao sair (`destroyCam`: primeiro `RenderScriptCams(false, false, 0)`, depois `DestroyCam`, depois `ClearFocus`). Seguir um jogador (órbita) e a câmara livre usam a mesma câmara; trocar de modo só muda a posição. Antes, cada troca fazia `RenderScriptCams` com transição de 300 ms e `DestroyCam` logo a seguir (destruir uma câmara a meio da transição crasha o GTA). Todas as posições passam por `Utils.SafeWorldPos` (`shared/utils.lua`, testada: limites do mapa x -5000..5000, y -5000..9000, z -50..1500; NaN/infinito/nil → ignora). Q/E e F no máximo uma vez a cada 250 ms. Jogador longe (PED ainda não chegou): o PED escondido e o foco vão para a posição que o servidor dá (`pvp:admin:spectateCoords`, assíncrono, um pedido de cada vez, desbloqueia aos 3 s). Cada ciclo corre num `pcall`: um erro tira-o do modo espectador de forma limpa (câmara, foco, PED visível, ecrã) e volta ao lobby, em vez de ficar preso no preto.
  - **Para o caster** (Antonio, 21/12 03:23): nomes por cima de cada jogador vivo na cor da equipa (atacantes vermelho, defensores azul; menores com a distância, até 300 m; `drawNames`, só para quem assiste, a seguir e na câmara livre); a **zona/tempestade** desenhada como os jogadores a veem (`spectatorState(game).storm` + `stormZ` → `Game.SetSpectatorStorm`/`Game.DrawSpectatorStorm` em `client/game.lua`; só desenha, sem dano nem minimapa) e o aviso "Zona a fechar"; e o **kill feed** da partida (`pvp:admin:spectateKill` para `game.spectators` → NUI `game:kill` → `AdminSpectate`).
  - **Ver o banimento de mapas** (Antonio, 21/12 03:31): `Matches.Watch(src, match)` (`server/matches.lua`) põe casters/staff a ver a aceitação e o veto em direto, só a ver (`match.watchers`; o payload leva `watching = true` e, no torneio, `labels` com o nome de cada equipa; `pvp:match:ban`/`accept` usam `playerMatch`, por isso as ações deles são ignoradas). A NUI usa o `VetoScreen` em modo só-leitura (também na fase de aceitar: "À espera que os jogadores aceitem · x/y") com o botão **Sair** (`pvp:match:unwatch`). Quando o jogo começa, `Matches.Start` passa-os sozinhos para o espectador no mundo (`Game.Spectate`); se a partida cair, voltam ao lobby (`Matches.Finish`). Entrar: `/assistir`, botão Assistir ou clique no jogo do bracket (agora também antes de o jogo começar) e, nas partidas do bracket, os casters livres no lobby entram sozinhos assim que a partida é criada (`Tournament.AutoWatch`). No `/torneio teste` só com `/assistir`.
  - **Sair só com Backspace** (03:24): o control 177 do GTA (`INPUT_CELLPHONE_CANCEL`) também é o botão direito do rato e o Esc, e o caster saía sem querer. Agora é um mapeamento próprio, `+pvp_sair_espectador` (`RegisterKeyMapping`, teclado, BACK; muda-se nas teclas do FiveM). Os botões do rato não fazem nada além de rodar a câmara e a roda o zoom.
  - Teclas (`client/admin.lua`, todas as outras ações do GTA desligadas): Q / E jogador anterior / seguinte (também ← →), rato roda a câmara à volta dele, roda do rato zoom; **F** câmara livre (WASD + rato, Espaço sobe, Ctrl desce, Shift rápido, Alt devagar; Q / E ou F voltam a seguir um jogador); **H** esconde/mostra as teclas; Backspace sai.
  - HUD (`AdminSpectate` em `web/src/pages/AdminPage.tsx`): placar com os nomes das equipas do torneio (`spectatorState(game).labels`, a partir de `match.tournament.names`/`teamOf`, segue a troca de lados), "A seguir: nome · equipa", vida/colete/arma/munição do seguido em baixo ao centro, teclas no canto inferior esquerdo. Pré-visualização: `npm run dev` com `?espectar=1` (ou `?espectar=livre`), ou o botão Assistir na aba Torneio.
  - Trocar um jogador de uma equipa: `/torneio equipa editar equipa:<equipa> sair:@membro entrar:@membro` (funciona antes e depois do bracket).
- **Canal com o bracket (opcional):** `set pvp_torneio_canal "<ID do canal>"` → o bot cria lá uma mensagem com o bracket e edita-a a cada mudança (ID guardado em `pvp_tournaments.mensagem_discord`).
- **Nomes:** o Discord liga-se à conta do jogo por `pvp_player_ids` (`discord:<id>`): no jogo aparece o nome do Clutch e o ID fixo; quem ainda não entrou aparece com o nome do Discord (marcado "Discord"). A NUI nunca recebe IDs do Discord.
- **Aba Torneio (`web/src/pages/TournamentPage.tsx`):** callback `pvp:tournament:get`; info (nome, formato, data, estado, prémios de `Tournament.Prizes`), faixa "A tua equipa" com o próximo jogo, separadores Pódio (quando termina), Bracket (colunas por ronda, 3.º lugar à parte, vencedor a verde, a própria equipa a amarelo, "Ao vivo") e Equipas; estado vazio "Inscrições por ticket no Discord". Atualiza sozinha com o evento `pvp:tournament:changed`. Pré-visualização: `npm run dev` e `?torneio=vazio | inscricoes | podio` (sem nada: bracket a meio).
- Os prémios (50€, VIP ACCESS ALL, 1.500 Coins) são só mostrados; a staff entrega-os à mão.
