// Bot do Discord do Clutch (o mesmo da whitelist: convars só do servidor discord:botToken e discord:guildId).
// Liga-se ao gateway do Discord para receber os comandos de barra e responde pela API REST. Comandos:
//   /playtime                      → top 10 de tempo de jogo
//   /playtime utilizador:@alguém   → tempo de jogo de quem tem esse Discord ligado à FiveM
//   /playtime jogador:<texto>      → "#123"/"123" (ID do jogador), menção/ID do Discord, nome, ou "top"
//   /jogadores [lista:true]        → jogadores online / máximo, quantos no lobby, na fila, em partida e na Ruína
//   /ruina jogadores | points | item | curar | reviver | lobby | inventario   (só staff, server/ruin_staff.lua)
//   /staff aviso mensagem:<texto> | kick jogador:#N [motivo] | painel     (só staff, server/admin.lua; painel → server/screens.lua)
//   /torneio criar | equipa registar/remover/editar | equipas | brackets gerar confirmar:True / ver / reabrir | resultado | terminar
//            | partida iniciar (uma de cada vez) | teste (1v1 do modo torneio) | estatisticas | desclassificar | caster adicionar/remover/lista   (só staff, server/tournament.lua)
//   Com a convar pvp_torneio_canal (ID de um canal), o bot mantém lá uma mensagem com o bracket atualizado.
//   Mensagem de estado do servidor (jogadores, partidas, restart) editada a cada minuto no canal pvp_status_canal.
// /playtime e /jogadores são abertos a todos (só leem). O tempo vem de pvp_players.playtime (server/playtime.lua)
// mais o que os jogadores ligados ainda não gravaram (export playtimeLive).
// /ruina e /staff: só quem tem um dos cargos de Config.Screens.Roles (os do painel dos ecrãs); as respostas só as vê quem
// usou o comando. Os jogadores escolhem-se pelo ID permanente (#N), com sugestões enquanto se escreve.
// Desligar sem tirar o token: set pvp_discord_comandos 0
'use strict';

const RES = GetCurrentResourceName();
const API = 'https://discord.com/api/v10';
const COLOR = 0xffb938;
const TAG = '[pvp] bot do Discord:';

const COMMANDS = [{
    name: 'playtime',
    description: 'Tempo de jogo no Clutch PvP (sem nada: top 10)',
    dm_permission: false,
    options: [
        { type: 6, name: 'utilizador', description: 'Membro do Discord (com o Discord ligado à FiveM)', required: false },
        { type: 3, name: 'jogador', description: 'ID do jogador (#123), nome, ID do Discord ou "top"', required: false, max_length: 64 },
    ],
}, {
    name: 'jogadores',
    description: 'Jogadores online agora no Clutch PvP',
    dm_permission: false,
    options: [
        { type: 5, name: 'lista', description: 'Mostrar também os nomes e IDs (por defeito: sim)', required: false },
    ],
}, {
    name: 'ruina',
    description: 'Staff: gerir os jogadores da Ruína',
    dm_permission: false,
    options: [
        { type: 1, name: 'jogadores', description: 'Quem está agora na Ruína (zona e Points)' },
        { type: 1, name: 'points', description: 'Dar Points (negativo tira)', options: [
            ruinPlayerOption(),
            { type: 4, name: 'quantidade', description: 'Points a dar; negativo para tirar', required: true, min_value: -100000000, max_value: 100000000 },
        ] },
        { type: 1, name: 'item', description: 'Dar ou tirar uma arma ou um carro', options: [
            ruinPlayerOption(),
            { type: 3, name: 'item', description: 'Arma ou carro', required: true, autocomplete: true, max_length: 40 },
            { type: 4, name: 'quantidade', description: '1 a 1000 (por defeito 1)', required: false, min_value: 1, max_value: 1000 },
            { type: 3, name: 'acao', description: 'Dar (por defeito) ou tirar', required: false,
                choices: [{ name: 'dar', value: 'dar' }, { name: 'tirar', value: 'tirar' }] },
        ] },
        { type: 1, name: 'curar', description: 'Encher a vida e o colete', options: [ruinPlayerOption()] },
        { type: 1, name: 'reviver', description: 'Reviver no sítio onde morreu', options: [ruinPlayerOption()] },
        { type: 1, name: 'lobby', description: 'Mandar para o lobby', options: [ruinPlayerOption()] },
        { type: 1, name: 'inventario', description: 'Ver o inventário, o contentor protegido e o stash', options: [ruinPlayerOption()] },
    ],
}, {
    name: 'staff',
    description: 'Staff: avisos no jogo e expulsar jogadores',
    dm_permission: false,
    options: [
        { type: 1, name: 'aviso', description: 'Aviso no ecrã de todos os jogadores ligados', options: [
            { type: 3, name: 'mensagem', description: 'Até 200 caracteres', required: true, max_length: 200 },
        ] },
        { type: 1, name: 'painel', description: 'Link para pores o teu IP na whitelist do painel dos ecrãs' },
        { type: 1, name: 'kick', description: 'Expulsar um jogador ligado', options: [
            { type: 3, name: 'jogador', description: 'ID do jogador (#123)', required: true, autocomplete: true, max_length: 12 },
            { type: 3, name: 'motivo', description: 'Aparece ao jogador', required: false, max_length: 120 },
        ] },
    ],
}, {
    name: 'torneio',
    description: 'Staff: torneio oficial 2v2 (equipas, bracket e resultados)',
    dm_permission: false,
    options: [
        { type: 1, name: 'criar', description: 'Criar o torneio e abrir as inscrições', options: [
            { type: 3, name: 'nome', description: 'Nome do torneio', required: true, min_length: 3, max_length: 48 },
            { type: 3, name: 'data', description: 'Data e hora (ex.: 21/12 18h ou 21/12/2026 18:00)', required: true, max_length: 32 },
        ] },
        { type: 2, name: 'equipa', description: 'Inscrever, remover ou editar uma equipa', options: [
            { type: 1, name: 'registar', description: 'Inscrever uma equipa de 2 jogadores', options: [
                { type: 3, name: 'nome', description: 'Nome da equipa (2 a 24 caracteres)', required: true, min_length: 2, max_length: 24 },
                { type: 6, name: 'jogador1', description: 'Primeiro jogador (membro do Discord)', required: true },
                { type: 6, name: 'jogador2', description: 'Segundo jogador (membro do Discord)', required: true },
            ] },
            { type: 1, name: 'remover', description: 'Tirar uma equipa (só antes de gerar o bracket)', options: [teamOption()] },
            { type: 1, name: 'editar', description: 'Trocar um jogador ou mudar o nome da equipa', options: [
                teamOption(),
                { type: 6, name: 'sair', description: 'Jogador que sai', required: false },
                { type: 6, name: 'entrar', description: 'Jogador que entra', required: false },
                { type: 3, name: 'nome', description: 'Nome novo da equipa', required: false, min_length: 2, max_length: 24 },
            ] },
        ] },
        { type: 1, name: 'equipas', description: 'Lista das equipas inscritas' },
        { type: 2, name: 'brackets', description: 'Gerar, ver ou apagar o bracket', options: [
            { type: 1, name: 'gerar', description: 'Sorteio do bracket: FECHA as inscrições (já não se inscreve mais ninguém)', options: [
                { type: 5, name: 'confirmar', description: 'True: gerar e fechar as inscrições agora', required: true },
            ] },
            { type: 1, name: 'ver', description: 'Ver o bracket e os resultados' },
            { type: 1, name: 'reabrir', description: 'Apagar o bracket e reabrir as inscrições (as equipas ficam todas)', options: [
                { type: 5, name: 'forcar', description: 'Mesmo com partidas já jogadas (apaga esses resultados)', required: false },
            ] },
        ] },
        { type: 1, name: 'resultado', description: 'Registar o vencedor de uma partida (avança no bracket)', options: [
            matchOption(),
            { type: 3, name: 'vencedor', description: 'Equipa que ganhou', required: true, autocomplete: true, max_length: 12 },
            { type: 3, name: 'pontos', description: 'Resultado, o do vencedor primeiro (ex.: 13-7)', required: false, max_length: 7 },
        ] },
        { type: 1, name: 'terminar', description: 'Fechar o torneio e mostrar o pódio', options: [
            { type: 5, name: 'forcar', description: 'Fechar mesmo sem a final jogada (sem pódio)', required: false },
        ] },
        { type: 2, name: 'partida', description: 'Partidas no servidor', options: [
            { type: 1, name: 'iniciar', description: 'Meter as duas equipas numa partida 2v2 (uma de cada vez; o vencedor grava-se sozinho)', options: [matchOption()] },
        ] },
        { type: 1, name: 'desclassificar', description: 'Desclassificar por falta (anular: /torneio resultado antes do jogo seguinte)', options: [
            matchOption(),
            { type: 3, name: 'quem', description: 'Equipa que faltou (ou as duas)', required: true, autocomplete: true, max_length: 12 },
        ] },
        { type: 1, name: 'estatisticas', description: 'Estatísticas do torneio: tops e de um jogador (só staff)', options: [
            { type: 6, name: 'membro', description: 'Ver um jogador (membro do Discord)', required: false },
            { type: 3, name: 'jogador', description: 'Ver um jogador (nome no jogo)', required: false, max_length: 32 },
        ] },
        { type: 1, name: 'teste', description: 'Teste 1v1 do modo torneio (todas as regras; não conta para o bracket nem MMR)', options: [
            { type: 6, name: 'jogador1', description: 'Primeiro jogador (ligado e no lobby)', required: true },
            { type: 6, name: 'jogador2', description: 'Segundo jogador (ligado e no lobby)', required: true },
            { type: 4, name: 'rondas', description: 'Rondas de cada lado (1 a 5; por omissão 5)', required: false, min_value: 1, max_value: 5 },
        ] },
        { type: 2, name: 'caster', description: 'Quem faz a live: assiste às partidas do torneio no jogo', options: [
            { type: 1, name: 'adicionar', description: 'Dar acesso de caster (entra a assistir cada partida do torneio)', options: [
                { type: 6, name: 'membro', description: 'Membro do Discord (com o Discord ligado à FiveM)', required: true },
            ] },
            { type: 1, name: 'remover', description: 'Tirar o acesso de caster', options: [
                { type: 6, name: 'membro', description: 'Membro do Discord', required: true },
            ] },
            { type: 1, name: 'lista', description: 'Ver os casters' },
        ] },
    ],
}];

function teamOption() {
    return { type: 3, name: 'equipa', description: 'Equipa do torneio', required: true, autocomplete: true, max_length: 12 };
}

function matchOption() {
    return { type: 3, name: 'partida', description: 'Partida do bracket', required: true, autocomplete: true, max_length: 12 };
}

function ruinPlayerOption() {
    return { type: 3, name: 'jogador', description: 'ID do jogador na Ruína (#123)', required: true, autocomplete: true, max_length: 12 };
}

// ---------------------------------------------------------------- base de dados

function query(sql, params) {
    return new Promise((resolve, reject) => {
        // Com um erro de SQL o oxmysql pode não chamar a callback: não deixar a resposta pendurada.
        const timer = setTimeout(() => reject(new Error('a base de dados não respondeu')), 10000);
        try {
            global.exports.oxmysql.query(sql, params, (rows) => { clearTimeout(timer); resolve(rows || []); });
        } catch (e) { clearTimeout(timer); reject(e); }
    });
}

/** Segundos ainda não gravados de quem está ligado: { [identifier]: segundos }. */
function liveSeconds() {
    try { return global.exports[RES].playtimeLive() || {}; } catch (e) { return {}; }
}

function displayName(row) {
    return row.nickname || `Jogador #${row.pid}`;
}

function formatTime(secs) {
    const total = Math.max(0, Math.floor(secs / 60));
    const h = Math.floor(total / 60), m = total % 60;
    return h > 0 ? `${h} h ${String(m).padStart(2, '0')} min` : `${m} min`;
}

function clean(text, max) {
    return String(text).replace(/[\\*_~`|>@<\[\]()]/g, (c) => '\\' + c).slice(0, max || 64);
}

const PLAYER_COLS = 'p.identifier, p.pid, p.nickname, p.playtime, p.created_at';

async function findByDiscord(discordId) {
    const rows = await query(`SELECT ${PLAYER_COLS} FROM pvp_player_ids i JOIN pvp_players p ON p.identifier = i.identifier
        WHERE i.value = ? ORDER BY i.last_seen DESC LIMIT 1`, [`discord:${discordId}`]);
    return rows[0];
}

async function findByPid(pid) {
    return (await query(`SELECT ${PLAYER_COLS} FROM pvp_players p WHERE p.pid = ?`, [pid]))[0];
}

/** Nome exato (sem distinguir maiúsculas) ou, se não houver, os que contêm o texto. */
async function findByName(text) {
    const exact = await query(`SELECT ${PLAYER_COLS} FROM pvp_players p WHERE p.nickname = ? LIMIT 1`, [text]);
    if (exact[0]) return { row: exact[0] };
    const like = '%' + text.replace(/[\\%_]/g, (c) => '\\' + c) + '%';
    const rows = await query(`SELECT ${PLAYER_COLS} FROM pvp_players p WHERE p.nickname LIKE ? ORDER BY p.playtime DESC LIMIT 6`, [like]);
    if (rows.length === 1) return { row: rows[0] };
    return { many: rows };
}

// ---------------------------------------------------------------- respostas

function embed(fields) {
    return Object.assign({ color: COLOR, footer: { text: 'Clutch PvP · tempo atualizado a cada 5 min' } }, fields);
}

function errorEmbed(text) {
    return { color: 0xff4f5e, title: '⏱️ Tempo de jogo', description: text };
}

async function topEmbed() {
    const live = liveSeconds();
    const rows = await query('SELECT p.identifier, p.pid, p.nickname, p.playtime FROM pvp_players p ORDER BY p.playtime DESC LIMIT 40', []);
    const list = rows.map((r) => ({ ...r, total: Number(r.playtime || 0) + (live[r.identifier] || 0), online: live[r.identifier] !== undefined }))
        .filter((r) => r.total > 0)
        .sort((a, b) => b.total - a.total)
        .slice(0, 10);
    if (list.length === 0) return embed({ title: '⏱️ Top 10 · tempo de jogo', description: 'Ainda não há tempo de jogo registado.' });
    const medals = ['🥇', '🥈', '🥉'];
    const lines = list.map((r, i) => `${medals[i] || `**${i + 1}.**`} ${clean(displayName(r))} · \`#${r.pid}\` — **${formatTime(r.total)}**${r.online ? ' 🟢' : ''}`);
    return embed({ title: '⏱️ Top 10 · tempo de jogo', description: lines.join('\n') });
}

function playerEmbed(row) {
    const live = liveSeconds();
    const online = live[row.identifier] !== undefined;
    const total = Number(row.playtime || 0) + (live[row.identifier] || 0);
    const fields = [
        { name: 'Tempo total', value: `**${formatTime(total)}**`, inline: true },
        { name: 'ID do jogador', value: `#${row.pid}`, inline: true },
        { name: 'Estado', value: online ? '🟢 Online' : '⚫ Offline', inline: true },
    ];
    return embed({ title: `⏱️ Tempo de jogo · ${clean(displayName(row))}`, fields });
}

async function playtimeCommand(options) {
    const get = (name) => (options || []).find((o) => o.name === name);
    const user = get('utilizador');
    let text = (get('jogador') && String(get('jogador').value).trim()) || '';

    if (user) {
        const row = await findByDiscord(user.value);
        return row ? playerEmbed(row) : errorEmbed(`<@${user.value}> ainda não tem conta no Clutch (ou não tem o Discord ligado à FiveM).`);
    }
    if (text === '' || text.toLowerCase() === 'top') return topEmbed();

    const mention = text.match(/^<@!?(\d{17,20})>$/) || text.match(/^(\d{17,20})$/);
    if (mention) {
        const row = await findByDiscord(mention[1]);
        return row ? playerEmbed(row) : errorEmbed('Esse Discord ainda não tem conta no Clutch (ou não tem o Discord ligado à FiveM).');
    }
    const pid = text.match(/^#?(\d{1,9})$/);
    if (pid) {
        const row = await findByPid(Number(pid[1]));
        return row ? playerEmbed(row) : errorEmbed(`Não há nenhum jogador com o ID #${pid[1]}.`);
    }
    const found = await findByName(text.slice(0, 32));
    if (found.row) return playerEmbed(found.row);
    if (found.many.length === 0) return errorEmbed(`Não encontrei nenhum jogador com o nome "${clean(text, 32)}".`);
    const names = found.many.slice(0, 5).map((r) => `• ${clean(displayName(r))} · \`#${r.pid}\``).join('\n');
    return errorEmbed(`Há vários jogadores com esse nome. Usa o ID (ex.: \`/playtime jogador:#${found.many[0].pid}\`):\n${names}`);
}

// ---------------------------------------------------------------- /jogadores

/** Jogadores carregados no pvp: [{ pid, name, status, ruin }]. */
function playersLive() {
    try {
        const list = global.exports[RES].playersLive();
        return Array.isArray(list) ? list : Object.values(list || {}); // tabela Lua vazia pode chegar como {}
    } catch (e) { return null; }
}

function jogadoresCommand(options) {
    const opt = (options || []).find((o) => o.name === 'lista');
    const showList = !opt || opt.value !== false;
    const connected = GetNumPlayerIndices(); // inclui quem ainda está a carregar
    const max = GetConvarInt('sv_maxclients', 0);
    const list = playersLive();
    const fields = [];
    if (list) {
        const count = (fn) => list.filter(fn).length;
        const ruin = count((p) => p.ruin);
        const inMatch = count((p) => !p.ruin && p.status === 'in_match');
        const queue = count((p) => !p.ruin && p.status === 'searching');
        const lobby = list.length - ruin - inMatch - queue;
        fields.push(
            { name: '🏠 Lobby', value: String(lobby), inline: true },
            { name: '🔎 Na fila', value: String(queue), inline: true },
            { name: '⚔️ Em partida', value: String(inMatch), inline: true },
        );
        if (ruin > 0) fields.push({ name: '🧟 Ruína', value: String(ruin), inline: true });
        if (connected > list.length) fields.push({ name: '⏳ A entrar', value: String(connected - list.length), inline: true });
        if (showList && list.length > 0) {
            const icon = (p) => p.ruin ? '🧟' : p.status === 'in_match' ? '⚔️' : p.status === 'searching' ? '🔎' : '🏠';
            const lines = [...list].sort((a, b) => (a.pid || 0) - (b.pid || 0)).map((p) => `${icon(p)} ${clean(p.name || `Jogador #${p.pid}`, 32)} · \`#${p.pid}\``);
            let text = '', shown = 0;
            for (const line of lines) {
                if (text.length + line.length + 1 > 1000) break;
                text += (text ? '\n' : '') + line;
                shown++;
            }
            if (shown < lines.length) text += `\n… e mais ${lines.length - shown}`;
            fields.push({ name: 'Online', value: text, inline: false });
        }
    }
    return {
        color: COLOR,
        title: '👥 Jogadores no Clutch PvP',
        description: `**${connected}${max > 0 ? ` / ${max}` : ''}** jogadores online`,
        fields,
        footer: { text: 'Clutch PvP' },
        timestamp: new Date().toISOString(),
    };
}

// ---------------------------------------------------------------- staff: /ruina e /staff

const STAFF_OK = 0x3ddc84;
const STAFF_FAIL = 0xff4f5e;

/** Lista vinda do Lua: uma tabela vazia chega como {}. */
function arr(v) {
    return Array.isArray(v) ? v : (v && typeof v === 'object' ? Object.values(v) : []);
}

function fmtPoints(n) {
    return String(Math.floor(Number(n) || 0)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ');
}

function staffRoles() {
    try { return arr(global.exports[RES].staffRoles()).map(String); } catch (e) { return []; }
}

/** Quem usou o comando tem um dos cargos da staff (Config.Screens.Roles)? */
function isStaff(it) {
    const roles = it.member && Array.isArray(it.member.roles) ? it.member.roles.map(String) : [];
    const allowed = staffRoles();
    return allowed.length > 0 && roles.some((r) => allowed.includes(r));
}

function staffName(it) {
    const m = it.member || {};
    const u = m.user || it.user || {};
    return String(m.nick || u.global_name || u.username || u.id || '?').slice(0, 32);
}

function staffBox(ok, text, title) {
    return { color: ok ? STAFF_OK : STAFF_FAIL, title: title || (ok ? '✅ Feito' : '⛔ Não deu'), description: String(text || (ok ? 'Feito.' : 'Algo de errado aconteceu')).slice(0, 2000) };
}

/** Chama um export do Lua que responde por callback (o último argumento). */
function callLua(fn, ...args) {
    return new Promise((resolve, reject) => {
        const timer = setTimeout(() => reject(new Error('o servidor não respondeu')), 10000);
        try {
            global.exports[RES][fn](...args, (res) => { clearTimeout(timer); resolve(res); });
        } catch (e) { clearTimeout(timer); reject(e); }
    });
}

function subcommand(it) {
    const sub = (it.data && Array.isArray(it.data.options) ? it.data.options : [])[0] || {};
    const opts = {};
    for (const o of sub.options || []) opts[o.name] = o.value;
    return { sub: sub.name || '', opts };
}

function ruinPlayersEmbed() {
    const list = arr(global.exports[RES].ruinPlayers());
    if (list.length === 0) return { color: COLOR, title: '🧟 Ruína', description: 'Ninguém na Ruína agora.' };
    const lines = list.map((p) => `${p.dead ? '💀' : p.hidden ? '👻' : '🟢'} ${clean(p.name || `Jogador #${p.pid}`, 32)} · \`#${p.pid}\` · ${clean(p.zone || '-', 24)} · **${fmtPoints(p.points)}** Points`);
    let text = '', shown = 0;
    for (const line of lines) {
        if (text.length + line.length + 1 > 3900) break;
        text += (text ? '\n' : '') + line;
        shown++;
    }
    if (shown < lines.length) text += `\n… e mais ${lines.length - shown}`;
    return { color: COLOR, title: `🧟 Ruína · ${list.length} ${list.length === 1 ? 'jogador' : 'jogadores'}`, description: text, footer: { text: '💀 morto · 👻 staff escondida (noclip/spectate)' } };
}

function inventoryEmbed(view) {
    const items = (list) => {
        const rows = arr(list).map((r) => `${r.count}x ${clean(r.label || r.name, 40)}`);
        const text = rows.join('\n');
        return text === '' ? '—' : text.length > 1000 ? text.slice(0, 990) + '\n…' : text;
    };
    return {
        color: COLOR,
        title: `🎒 ${clean(view.name || '?', 32)} · #${view.pid}`,
        description: `**${fmtPoints(view.points)}** Points · ${view.kills || 0} kills · ${view.deaths || 0} mortes`,
        fields: [
            { name: 'Inventário', value: items(view.inventory), inline: true },
            { name: 'Contentor protegido', value: items(view.protected), inline: true },
            { name: 'Stash', value: items(view.stash), inline: true },
        ],
    };
}

const RUIN_ACTIONS = {
    points: (o) => ['points', { value: o.quantidade }],
    item: (o) => [o.acao === 'tirar' ? 'takeItem' : 'giveItem', { item: o.item, count: o.quantidade || 1 }],
    curar: () => ['heal', {}],
    reviver: () => ['revive', {}],
    lobby: () => ['lobby', {}],
    inventario: () => ['inventory', {}],
};

async function ruinaCommand(it) {
    const { sub, opts } = subcommand(it);
    if (sub === 'jogadores') return ruinPlayersEmbed();
    const make = RUIN_ACTIONS[sub];
    if (!make) return staffBox(false, 'Comando desconhecido.');
    const [action, data] = make(opts);
    data.pid = String(opts.jogador || '').trim();
    const res = await callLua('ruinStaff', action, data, staffName(it));
    if (!res || !res.ok) return staffBox(false, res && res.error);
    if (action === 'inventory' && res.view) return inventoryEmbed(res.view);
    return staffBox(true, res.message);
}

function staffCommand(it) {
    const { sub, opts } = subcommand(it);
    const by = staffName(it);
    if (sub === 'aviso') {
        const sent = global.exports[RES].staffWarn(String(opts.mensagem || ''), by);
        return sent ? staffBox(true, `Aviso no ecrã de todos os jogadores:\n> ${clean(sent, 200)}`) : staffBox(false, 'Escreve uma mensagem.');
    }
    if (sub === 'painel') {
        const u = (it.member && it.member.user) || it.user || {};
        const url = global.exports[RES].painelLink(String(u.id || ''), by);
        return staffBox(true, `Abre este link no computador e no browser onde queres ver o painel. Serve uma vez, durante 10 minutos, `
            + `e o IP de onde o abrires fica com acesso ao painel durante 30 dias.\n\n${url}\n\nNão o partilhes: quem o abrir primeiro fica com o acesso.`,
            '🖥️ Painel dos ecrãs');
    }
    if (sub === 'kick') {
        const res = global.exports[RES].staffKick(String(opts.jogador || ''), String(opts.motivo || ''), by);
        return res && res.ok ? staffBox(true, res.message) : staffBox(false, res && res.error);
    }
    return staffBox(false, 'Comando desconhecido.');
}

/** Sugestões enquanto se escreve: jogadores (da Ruína ou todos, no kick) e itens da Ruína. */
function autocompleteChoices(it) {
    if (!isStaff(it)) return [];
    if (it.data.name === 'torneio') return torneioChoices(it);
    const { sub } = subcommand(it);
    const subOpts = ((it.data.options || [])[0] || {}).options || [];
    const focused = subOpts.find((o) => o.focused);
    if (!focused) return [];
    const q = String(focused.value || '').trim().toLowerCase().replace(/^#/, '');
    const short = (s) => String(s).slice(0, 100);
    if (focused.name === 'jogador') {
        const all = it.data.name === 'staff' ? arr(playersLive()) : arr(global.exports[RES].ruinPlayers());
        return all.filter((p) => !q || String(p.pid).startsWith(q) || String(p.name || '').toLowerCase().includes(q))
            .sort((a, b) => (a.pid || 0) - (b.pid || 0)).slice(0, 25)
            .map((p) => ({ name: short(`${p.name || 'Jogador'} · #${p.pid}${p.zone ? ` · ${p.zone}` : ''}`), value: `#${p.pid}` }));
    }
    if (focused.name === 'item' && sub === 'item') {
        return arr(global.exports[RES].ruinItems())
            .filter((i) => !q || String(i.name).includes(q) || String(i.label || '').toLowerCase().includes(q)).slice(0, 25)
            .map((i) => ({ name: short(`${i.label} (${i.type === 'weapon' ? 'arma' : 'carro'})`), value: String(i.name) }));
    }
    return [];
}

// ---------------------------------------------------------------- staff: /torneio (server/tournament.lua)

const TOURNEY_COLOR = 0xffb938;
const STATE_LABEL = { inscricoes: 'Inscrições abertas', a_decorrer: 'A decorrer', terminado: 'Terminado' };
const MATCH_ICON = { pendente: '⏳', pronto: '🟡', a_jogar: '🔴', terminado: '✅', bye: '➖' };
const MEDALS = ['🥇', '🥈', '🥉'];

function tourneyState() {
    try { return global.exports[RES].tournamentState() || null; } catch (e) { return null; }
}

/** Subcomando com grupo ("equipa registar") ou sem ("criar"), as opções e a que está a ser escrita (autocompletar). */
function tourneySub(it) {
    let opt = (it.data && Array.isArray(it.data.options) ? it.data.options : [])[0] || {};
    let path = opt.name || '';
    if (opt.type === 2) {
        opt = (opt.options || [])[0] || {};
        path += ' ' + (opt.name || '');
    }
    const opts = {};
    let focused = null;
    for (const o of opt.options || []) {
        opts[o.name] = o.value;
        if (o.focused) focused = o;
    }
    return { path, opts, focused };
}

/** Nome de um membro escolhido numa opção de utilizador (alcunha no servidor, nome global ou utilizador). */
function resolvedName(it, id) {
    const r = (it.data && it.data.resolved) || {};
    const m = (r.members || {})[id] || {};
    const u = (r.users || {})[id] || {};
    return String(m.nick || u.global_name || u.username || '').slice(0, 64);
}

function resolvedBot(it, id) {
    const u = (((it.data && it.data.resolved) || {}).users || {})[id];
    return !!(u && u.bot);
}

function teamMap(st) {
    const map = {};
    for (const tm of arr(st && st.teams)) map[tm.id] = tm;
    return map;
}

function teamText(tm) {
    return tm ? `**${clean(tm.name, 24)}**` : '*a definir*';
}

function matchLine(m, teams) {
    const a = teams[m.a], b = teams[m.b];
    if (m.state === 'bye') return `${MATCH_ICON.bye} \`P${m.id}\` ${teamText(a || b)} passa (sem adversário)`;
    const score = m.scoreA !== false && m.scoreA != null ? ` ${m.scoreA}–${m.scoreB} ` : ' vs ';
    const name = (tm, id) => (m.winner && m.winner === id ? `🏅${teamText(tm)}` : tm ? clean(tm.name, 24) : '*a definir*');
    const dq = m.dq === 'ab' ? ' (faltaram as duas)' : m.dq === 'a' ? ` (${clean((a || {}).name || '?', 24)} faltou)` : m.dq === 'b' ? ` (${clean((b || {}).name || '?', 24)} faltou)` : '';
    return `${MATCH_ICON[m.state] || '•'} \`P${m.id}\` ${name(a, m.a)}${m.dq ? ' vs ' : score}${name(b, m.b)}${dq}`;
}

function fieldText(lines) {
    let text = '';
    for (const line of lines) {
        if (text.length + line.length + 1 > 1000) { text += '\n…'; break; }
        text += (text ? '\n' : '') + line;
    }
    return text || '—';
}

function headerText(st) {
    const date = st.date ? String(st.date).replace(/^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}).*$/, '$3/$2/$1 às $4:$5') : '-';
    const by = st.generatedBy && st.state !== 'inscricoes' ? `\nBracket gerado por **${clean(st.generatedBy, 64)}**` : '';
    return `**${clean(st.format || '2v2', 8)}** · ${date} · ${STATE_LABEL[st.state] || st.state} · ${arr(st.teams).length} equipas${by}`;
}

function podiumLines(st, teams) {
    const p = st.podium || {};
    const prizes = arr(st.prizes);
    return [p.first, p.second, p.third].map((id, i) => (id ? `${MEDALS[i]} ${teamText(teams[id])}${prizes[i] ? ` — ${clean(prizes[i].text, 60)}` : ''}` : null))
        .filter(Boolean);
}

function noTourney() {
    return staffBox(false, 'Ainda não há nenhum torneio. Cria um com `/torneio criar`.');
}

function teamsEmbed(st) {
    if (!st) return noTourney();
    const list = arr(st.teams);
    const lines = list.map((tm, i) => `\`${tm.seed ? '#' + tm.seed : String(i + 1).padStart(2, ' ')}\` ${teamText(tm)} — <@${tm.discord1}> (${clean(tm.name1, 24)}) & <@${tm.discord2}> (${clean(tm.name2, 24)})`);
    let text = headerText(st) + '\n\n';
    if (lines.length === 0) text += 'Ainda não há equipas inscritas. Usa `/torneio equipa registar`.';
    for (const line of lines) {
        if (text.length + line.length > 3900) { text += '\n…'; break; }
        text += line + '\n';
    }
    return { color: TOURNEY_COLOR, title: `👥 ${clean(st.name, 48)} · equipas`, description: text, footer: { text: 'Entre parênteses: o nome no jogo (ou no Discord, se ainda não entrou)' } };
}

function bracketEmbed(st) {
    if (!st) return noTourney();
    const teams = teamMap(st);
    const matches = arr(st.matches);
    const fields = [];
    if (matches.length === 0) {
        return { color: TOURNEY_COLOR, title: `🏆 ${clean(st.name, 48)}`, description: headerText(st) + '\n\nO bracket ainda não foi gerado (`/torneio brackets gerar`).' };
    }
    for (let r = 1; r <= st.rounds; r++) {
        const round = matches.filter((m) => m.round === r && !m.third).sort((x, y) => x.position - y.position);
        if (round.length) fields.push({ name: round[0].label, value: fieldText(round.map((m) => matchLine(m, teams))), inline: false });
    }
    const third = matches.find((m) => m.third);
    if (third) fields.push({ name: '3.º lugar', value: matchLine(third, teams), inline: false });
    const lives = arr(st.lives).length ? arr(st.lives) : st.live ? [st.live] : [];
    if (lives.length) {
        const lines = lives.map((L) => {
            const score = L.scoreA !== undefined && L.scoreA !== null
                ? ` **${L.scoreA} - ${L.scoreB}** · ${L.overtime ? `prolongamento, ronda ${L.otRound}` : `ronda ${L.round}`}` : '';
            return `\`P${L.id}\` **${clean(L.a, 24)}** vs **${clean(L.b, 24)}**${L.playing ? score : ' (a aceitar / a escolher o mapa)'}`;
        });
        fields.unshift({ name: '🔴 Ao vivo', inline: false, value: fieldText(lines) });
    }
    const podium = podiumLines(st, teams);
    if (podium.length) fields.push({ name: st.state === 'terminado' ? 'Pódio' : 'Pódio (provisório)', value: podium.join('\n'), inline: false });
    return {
        color: TOURNEY_COLOR, title: `🏆 ${clean(st.name, 48)} · bracket`, description: headerText(st), fields,
        footer: { text: '⏳ à espera · 🟡 pronta · 🔴 a decorrer · ✅ terminada · ➖ sem adversário · Pn = n.º da partida' },
        timestamp: new Date().toISOString(),
    };
}

function castersEmbed(st) {
    const list = arr(st && st.casters);
    const text = list.length
        ? list.map((c) => `🎥 <@${c.discord}> (${clean(c.name, 32)})`).join('\n')
        : 'Ainda não há casters. Adiciona com `/torneio caster adicionar`.';
    return { color: TOURNEY_COLOR, title: '🎥 Casters do torneio', description: text,
        footer: { text: 'Entram sozinhos a assistir cada partida do torneio (ligados e no lobby). No jogo: /assistir ou botão Assistir na aba Torneio.' } };
}

function finishEmbed(st, res) {
    if (!st || !st.podium) return staffBox(true, res.message);
    return { color: TOURNEY_COLOR, title: `🏆 ${clean(st.name, 48)} · pódio`, description: podiumLines(st, teamMap(st)).join('\n'), footer: { text: 'Os prémios são entregues pela staff' } };
}

/** Mensagem do bracket num canal (convar pvp_torneio_canal): cria-a uma vez e depois edita-a. */
async function updateTourneyChannel() {
    const channel = GetConvar('pvp_torneio_canal', '');
    const st = tourneyState();
    if (!/^\d{17,20}$/.test(channel) || !st) return;
    const body = { embeds: [st.matches && arr(st.matches).length ? bracketEmbed(st) : teamsEmbed(st)], allowed_mentions: { parse: [] } };
    if (st.message) {
        try { return await rest('PATCH', `/channels/${channel}/messages/${st.message}`, body); } catch (e) {
            if (!/HTTP 404/.test(e.message)) throw e; // apagada: cria outra
        }
    }
    const msg = await rest('POST', `/channels/${channel}/messages`, body);
    if (msg && msg.id) global.exports[RES].tournamentSetMessage(st.id, String(msg.id));
}

// Placar ao vivo e resultado final (server/tournament.lua, TriggerEvent): edita a mensagem do bracket no canal no
// máximo 1 vez a cada 20 s (a última atualização nunca se perde: fica marcada para o fim da espera).
// Avisos do torneio (desclassificações, bracket por gerar à hora): mensagem nova no canal do torneio, se houver.
on('pvp:tournament:notice', (text) => {
    const channel = GetConvar('pvp_torneio_canal', '');
    if (!/^\d{17,20}$/.test(channel) || typeof text !== 'string') return;
    rest('POST', `/channels/${channel}/messages`, { content: text.slice(0, 1900), allowed_mentions: { parse: [] } })
        .catch((e) => console.log(`${TAG} não consegui enviar o aviso do torneio: ${e.message}`));
});

let channelTimer = null;
let channelLast = 0;
on('pvp:tournament:channel', () => {
    if (channelTimer) return;
    const wait = Math.max(0, channelLast + 20000 - Date.now());
    channelTimer = setTimeout(() => {
        channelTimer = null;
        channelLast = Date.now();
        updateTourneyChannel().catch((e) => console.log(`${TAG} não consegui atualizar o bracket no canal: ${e.message}`));
    }, wait);
});

const TOURNEY_ACTIONS = {
    'criar': (o) => ['create', { nome: o.nome, data: o.data }],
    'equipa registar': (o, it) => ['teamAdd', { nome: o.nome, p1: o.jogador1, p2: o.jogador2, n1: resolvedName(it, o.jogador1), n2: resolvedName(it, o.jogador2) }],
    'equipa remover': (o) => ['teamRemove', { equipa: o.equipa }],
    'equipa editar': (o, it) => ['teamEdit', { equipa: o.equipa, sair: o.sair, entrar: o.entrar, nentrar: o.entrar && resolvedName(it, o.entrar), nome: o.nome }],
    'brackets gerar': (o) => ['generate', { confirmar: o.confirmar === true }],
    'brackets reabrir': (o) => ['reopen', { forcar: o.forcar === true }],
    'resultado': (o) => ['result', { partida: o.partida, vencedor: o.vencedor, pontos: o.pontos }],
    'terminar': (o) => ['finish', { forcar: o.forcar === true }],
    'partida iniciar': (o) => ['start', { partida: o.partida }],
    'desclassificar': (o) => ['disqualify', { partida: o.partida, equipa: o.quem }],
    'teste': (o) => ['test', { p1: o.jogador1, p2: o.jogador2, rondas: o.rondas }],
    'caster adicionar': (o, it) => ['casterAdd', { membro: o.membro, nome: resolvedName(it, o.membro) }],
    'caster remover': (o) => ['casterRemove', { membro: o.membro }],
};

/** /torneio estatisticas: tops do torneio (top 5 de cada) ou as estatísticas de um jogador. */
function statsEmbed(res) {
    const s = res.stats || {};
    const pl = res.player;
    if (pl) {
        return { color: TOURNEY_COLOR, title: `📊 ${clean(pl.name, 32)} · ${clean(s.tournament || 'torneio', 40)}`,
            description: pl.teamName ? `Equipa: **${clean(pl.teamName, 24)}**` : undefined,
            fields: [
                { name: 'Partidas', value: `${pl.matches} (${pl.wins} vitórias)`, inline: true },
                { name: 'K / D / A', value: `${pl.kills} / ${pl.deaths} / ${pl.assists}`, inline: true },
                { name: 'K/D', value: Number(pl.kd).toFixed(2), inline: true },
                { name: 'Headshots', value: `${pl.headshots} (${pl.hsPct}%)`, inline: true },
                { name: 'Dano', value: `${pl.damage} (média ${pl.avgDamage})`, inline: true },
                { name: 'MVP', value: String(pl.mvps), inline: true },
            ] };
    }
    const tops = s.tops || {};
    const list = (arrIn, fmt) => {
        const a = arr(arrIn);
        return a.length ? a.map((p, i) => `${['🥇', '🥈', '🥉', '4.', '5.'][i]} ${clean(p.name, 20)} — **${fmt(p)}**`).join('\n') : '—';
    };
    const teams = arr(s.teams).slice(0, 5).map((t, i) => `${i + 1}. ${clean(t.name, 20)} — **${t.kills}** kills · K/D ${Number(t.kd).toFixed(2)}`).join('\n') || '—';
    return { color: TOURNEY_COLOR, title: `📊 Estatísticas · ${clean(s.tournament || 'torneio', 48)}`,
        description: arr(s.players).length ? `${arr(s.players).length} jogadores com partidas jogadas.` : 'Ainda não há partidas do torneio jogadas no servidor.',
        fields: [
            { name: 'Mais kills', value: list(tops.kills, (p) => p.kills), inline: true },
            { name: `Melhor K/D (mín. ${s.kdMin || 1} partida${(s.kdMin || 1) > 1 ? 's' : ''})`, value: list(tops.kd, (p) => Number(p.kd).toFixed(2)), inline: true },
            { name: 'Mais headshots', value: list(tops.headshots, (p) => p.headshots), inline: true },
            { name: `Melhor % HS (mín. ${s.hsMin || 10} kills)`, value: list(tops.hsPct, (p) => `${p.hsPct}%`), inline: true },
            { name: 'Mais dano', value: list(tops.damage, (p) => p.damage), inline: true },
            { name: 'Mais MVPs', value: list(tops.mvps, (p) => p.mvps), inline: true },
            { name: 'Equipas', value: teams, inline: false },
        ],
        footer: { text: 'Só partidas do bracket jogadas no servidor (os testes não contam). Um jogador: /torneio estatisticas jogador:' } };
}

async function torneioCommand(it) {
    const { path, opts } = tourneySub(it);
    if (path === 'estatisticas') {
        const res = await callLua('tournamentCmd', 'stats', { membro: opts.membro ? String(opts.membro) : '', jogador: opts.jogador ? String(opts.jogador) : '' }, staffName(it));
        if (!res || !res.ok) return staffBox(false, res && res.error);
        return statsEmbed(res);
    }
    if (path === 'equipas') return teamsEmbed(tourneyState());
    if (path === 'brackets ver') return bracketEmbed(tourneyState());
    if (path === 'caster lista') return castersEmbed(tourneyState());
    const make = TOURNEY_ACTIONS[path];
    if (!make) return staffBox(false, 'Comando desconhecido.');
    for (const id of [opts.jogador1, opts.jogador2, opts.entrar, opts.membro]) {
        if (id && resolvedBot(it, id)) return staffBox(false, `<@${id}> é um bot.`);
    }
    const [action, raw] = make(opts, it);
    const data = {};
    for (const [k, v] of Object.entries(raw)) if (v !== undefined && v !== null && v !== '') data[k] = typeof v === 'boolean' ? v : String(v);
    const res = await callLua('tournamentCmd', action, data, staffName(it));
    if (!res || !res.ok) return staffBox(false, res && res.error);
    updateTourneyChannel().catch((e) => console.log(`${TAG} não consegui atualizar o bracket no canal: ${e.message}`));
    if (action === 'finish') return finishEmbed(tourneyState(), res);
    if (action === 'generate') return Object.assign(bracketEmbed(tourneyState()), { title: '✅ Bracket gerado' });
    return staffBox(true, res.message);
}

/** Sugestões do /torneio: equipas, partidas do bracket e o vencedor (as duas equipas da partida escolhida). */
function torneioChoices(it) {
    const { path, opts, focused } = tourneySub(it);
    const st = tourneyState();
    if (!focused || !st) return [];
    const q = String(focused.value || '').trim().toLowerCase().replace(/^[#p]/, '');
    const teams = teamMap(st);
    const short = (s) => String(s).slice(0, 100);
    if (focused.name === 'equipa') {
        return arr(st.teams).filter((tm) => !q || String(tm.name).toLowerCase().includes(q) || String(tm.name1).toLowerCase().includes(q)
            || String(tm.name2).toLowerCase().includes(q)).slice(0, 25)
            .map((tm) => ({ name: short(`${tm.name} · ${tm.name1} & ${tm.name2}`), value: String(tm.id) }));
    }
    if (focused.name === 'partida') {
        const ok = path === 'partida iniciar' || path === 'desclassificar' ? (m) => m.state === 'pronto' : (m) => (m.state === 'pronto' || m.state === 'terminado') && m.a && m.b;
        return arr(st.matches).filter(ok)
            .map((m) => ({ m, label: `P${m.id} · ${m.third ? '3.º lugar' : `${m.label} #${m.position}`} · ${(teams[m.a] || {}).name || '?'} vs ${(teams[m.b] || {}).name || '?'}${m.state === 'terminado' ? ' (corrigir)' : ''}` }))
            .filter((x) => !q || x.label.toLowerCase().includes(q))
            .sort((x, y) => (x.m.state === 'pronto' ? 0 : 1) - (y.m.state === 'pronto' ? 0 : 1) || x.m.round - y.m.round || x.m.position - y.m.position)
            .slice(0, 25).map((x) => ({ name: short(x.label), value: String(x.m.id) }));
    }
    if (focused.name === 'quem') {
        const m = arr(st.matches).find((x) => String(x.id) === String(opts.partida || '').replace(/^p/i, ''));
        const ids = m ? [m.a, m.b].filter(Boolean) : [];
        const list = ids.map((id) => teams[id]).filter(Boolean).map((tm) => ({ name: short(`${tm.name} · ${tm.name1} & ${tm.name2}`), value: String(tm.id) }));
        if (ids.length === 2) list.push({ name: 'As duas equipas (faltaram as duas)', value: 'ambas' });
        return list.filter((c) => !q || c.name.toLowerCase().includes(q));
    }
    if (focused.name === 'vencedor') {
        const m = arr(st.matches).find((x) => String(x.id) === String(opts.partida || '').replace(/^p/i, ''));
        const ids = m ? [m.a, m.b].filter(Boolean) : [];
        return ids.map((id) => teams[id]).filter(Boolean).filter((tm) => !q || String(tm.name).toLowerCase().includes(q))
            .map((tm) => ({ name: short(`${tm.name} · ${tm.name1} & ${tm.name2}`), value: String(tm.id) }));
    }
    return [];
}

// ---------------------------------------------------------------- REST

let token = '';
let appId = '';

async function rest(method, path, body) {
    const res = await fetch(API + path, {
        method,
        headers: { Authorization: `Bot ${token}`, 'Content-Type': 'application/json', 'User-Agent': 'DiscordBot (clutch-pvp, 1.0)' },
        body: body === undefined ? undefined : JSON.stringify(body),
    });
    if (!res.ok) throw new Error(`${method} ${path.replace(/\/interactions\/\d+\/[^/]+/, '/interactions/…').replace(/\/webhooks\/\d+\/[^/]+/, '/webhooks/…')} → HTTP ${res.status}`);
    return res.status === 204 ? null : res.json().catch(() => null);
}

async function registerCommands() {
    const guild = GetConvar('discord:guildId', '');
    // POST cria ou atualiza só este comando (pelo nome); os outros comandos da aplicação ficam como estão.
    const path = guild ? `/applications/${appId}/guilds/${guild}/commands` : `/applications/${appId}/commands`;
    for (const cmd of COMMANDS) await rest('POST', path, cmd);
    console.log(`${TAG} comandos ${COMMANDS.map((c) => '/' + c.name).join(', ')} registados ${guild ? 'no servidor do Discord' : '(global)'}`);
}

const STAFF_COMMANDS = { ruina: true, staff: true, torneio: true };

async function onInteraction(it) {
    const name = it.data && it.data.name;
    if (it.type === 4 && STAFF_COMMANDS[name]) { // autocompletar (tem de responder em 3 s, sem "a pensar")
        let choices = [];
        try { choices = autocompleteChoices(it); } catch (e) { console.log(`${TAG} erro nas sugestões do /${name}: ${e && e.message}`); }
        return rest('POST', `/interactions/${it.id}/${it.token}/callback`, { type: 8, data: { choices } })
            .catch((e) => console.log(`${TAG} ${e.message}`));
    }
    if (it.type !== 2 || (name !== 'playtime' && name !== 'jogadores' && !STAFF_COMMANDS[name])) return;
    const staff = STAFF_COMMANDS[name] === true;
    if (staff && !isStaff(it)) {
        return rest('POST', `/interactions/${it.id}/${it.token}/callback`,
            { type: 4, data: { flags: 64, embeds: [staffBox(false, 'Só a staff do Clutch pode usar este comando.')] } })
            .catch((e) => console.log(`${TAG} ${e.message}`));
    }
    // Resposta "a pensar" logo (o Discord só espera 3 s); depois edita com o resultado. A da staff só a vê quem a pediu.
    try {
        await rest('POST', `/interactions/${it.id}/${it.token}/callback`, staff ? { type: 5, data: { flags: 64 } } : { type: 5 });
    } catch (e) { console.log(`${TAG} ${e.message}`); return; }
    let result;
    try {
        if (name === 'ruina') result = await ruinaCommand(it);
        else if (name === 'staff') result = staffCommand(it);
        else if (name === 'torneio') result = await torneioCommand(it);
        else result = name === 'jogadores' ? jogadoresCommand(it.data.options) : await playtimeCommand(it.data.options);
        if (staff) console.log(`${TAG} /${name} ${name === 'torneio' ? tourneySub(it).path : subcommand(it).sub} por ${staffName(it)}`);
    } catch (e) {
        console.log(`${TAG} erro no /${name}: ${e && e.message}`);
        result = staff ? staffBox(false, 'Não consegui fazer isso agora. Tenta de novo daqui a pouco.')
            : errorEmbed('Não consegui ler isso agora. Tenta de novo daqui a pouco.');
    }
    try {
        await rest('PATCH', `/webhooks/${it.application_id || appId}/${it.token}/messages/@original`,
            { embeds: [result], allowed_mentions: { parse: [] } });
    } catch (e) { console.log(`${TAG} ${e.message}`); }
}

// ---------------------------------------------------------------- mensagem de estado do servidor (canal)
// Convar pvp_status_canal: ID do canal onde o bot mantém UMA mensagem com o estado do servidor, editada a cada
// minuto (por defeito o "server status" do Discord do Clutch; "0" desliga). O ID da mensagem fica em KVP; sem ele,
// procura a última mensagem de estado do bot no canal antes de criar outra, para não haver repetidas.
// pvp_status_connect: link do botão "Entrar no servidor". O "atualizado há X" mostra quando o servidor parou de
// atualizar (com o servidor em baixo a mensagem deixa de mudar).

const STATUS_KVP = 'pvp:discord:status';
const STATUS_MARK = 'Clutch PvP · estado do servidor';
const STATUS_EVERY = 60000;

function statusChannel() {
    const id = GetConvar('pvp_status_canal', '1582402622294466791');
    return /^\d{17,20}$/.test(id) ? id : '';
}

function fmtUptime(secs) {
    const m = Math.floor(Math.max(0, secs) / 60), h = Math.floor(m / 60), d = Math.floor(h / 24);
    if (d > 0) return `${d} d ${h % 24} h`;
    if (h > 0) return `${h} h ${String(m % 60).padStart(2, '0')} min`;
    return `${m} min`;
}

function statusData() {
    try { return global.exports[RES].serverStatus() || null; } catch (e) { return null; }
}

function statusEmbed(st) {
    const now = Math.floor(Date.now() / 1000);
    if (!st) {
        return { color: 0xff4f5e, title: '🟠 Clutch PvP · a arrancar', description: `O servidor está a ligar.\nAtualizado <t:${now}:R>`,
            footer: { text: STATUS_MARK } };
    }
    const c = st.counts || {};
    const players = Math.max(Number(st.connected || 0), Number(c.players || 0));
    const max = Number(st.max || 0);
    const loading = Math.max(0, players - Number(c.players || 0));
    const head = st.staffOnly ? '🟠 Clutch PvP · só staff' : '🟢 Clutch PvP · online';
    const lines = [`**${players}${max > 0 ? ` / ${max}` : ''}** jogadores online`];
    if (st.staffOnly) lines.push(`🔒 Entrada só para a staff${st.reopen ? ` · voltamos a abrir às ${clean(st.reopen, 16)}` : ''}`);
    if (st.restartAt) lines.push(`🔁 Restart agendado <t:${st.restartAt}:R> (<t:${st.restartAt}:t>)`);
    lines.push(`Atualizado <t:${now}:R>`);
    const fields = [
        { name: '🏠 Lobby', value: String(c.lobby || 0), inline: true },
        { name: '🔎 Na fila', value: String(c.queue || 0), inline: true },
        { name: '⚔️ Em partida', value: String(c.match || 0), inline: true },
        { name: '🧟 Ruína', value: String(c.ruin || 0), inline: true },
    ];
    if (loading > 0) fields.push({ name: '⏳ A entrar', value: String(loading), inline: true });
    fields.push({ name: '⏱️ Ligado há', value: fmtUptime(Number(st.uptime || 0)), inline: true });
    const matches = arr(st.matches);
    let text = '';
    if (matches.length === 0) text = 'Nenhuma partida agora.';
    else {
        let shown = 0;
        for (const m of matches) {
            const line = `**${clean(m.mode || '?', 16)}** · ${clean(m.map || '?', 24)} · ${m.phase === 'loading' ? 'a carregar' : `ronda ${m.round || 1}`}` +
                ` · ${m.a || 0}–${m.d || 0} · ${m.players || 0} jog.${m.spectators ? ` · 👁️ ${m.spectators}` : ''}`;
            if (text.length + line.length + 1 > 1000) break;
            text += (text ? '\n' : '') + line;
            shown++;
        }
        if (shown < matches.length) text += `\n… e mais ${matches.length - shown}`;
    }
    fields.push({ name: `🎮 Partidas a decorrer (${matches.length})`, value: text, inline: false });
    return { color: st.staffOnly ? 0xff9f1c : 0x3ddc84, title: head, description: lines.join('\n'), fields,
        footer: { text: `${STATUS_MARK} · atualiza a cada minuto` }, timestamp: new Date().toISOString() };
}

function statusBody() {
    const body = { embeds: [statusEmbed(statusData())], allowed_mentions: { parse: [] } };
    const link = GetConvar('pvp_status_connect', 'https://cfx.re/join/7b3ko8r');
    if (/^https:\/\/\S+$/.test(link)) {
        body.components = [{ type: 1, components: [{ type: 2, style: 5, label: 'Entrar no servidor', emoji: { name: '🎮' }, url: link }] }];
    }
    return body;
}

function statusSaved(channel) {
    try {
        const v = JSON.parse(GetResourceKvpString(STATUS_KVP) || 'null');
        return v && v.channel === channel ? v.message : null;
    } catch (e) { return null; }
}

/** Última mensagem de estado deste bot no canal (se o KVP se perdeu). */
async function statusFind(channel) {
    const me = await rest('GET', '/users/@me');
    const list = await rest('GET', `/channels/${channel}/messages?limit=50`);
    const found = (list || []).find((m) => m.author && me && m.author.id === me.id
        && (m.embeds || []).some((e) => e.footer && String(e.footer.text || '').startsWith(STATUS_MARK)));
    return found ? found.id : null;
}

let statusMessage = null;
let statusBusy = false;
let statusFails = 0;

async function updateStatusChannel() {
    const channel = statusChannel();
    if (!channel || !token || statusBusy) return;
    statusBusy = true;
    try {
        const body = statusBody();
        if (!statusMessage) statusMessage = statusSaved(channel) || await statusFind(channel);
        if (statusMessage) {
            try { await rest('PATCH', `/channels/${channel}/messages/${statusMessage}`, body); statusFails = 0; return; } catch (e) {
                if (!/HTTP 404/.test(e.message)) throw e; // apagada: cria outra
                statusMessage = null;
            }
        }
        const msg = await rest('POST', `/channels/${channel}/messages`, body);
        if (msg && msg.id) {
            statusMessage = String(msg.id);
            SetResourceKvp(STATUS_KVP, JSON.stringify({ channel, message: statusMessage }));
            console.log(`${TAG} mensagem de estado criada no canal ${channel}`);
        }
        statusFails = 0;
    } catch (e) {
        statusFails++;
        if (statusFails === 1 || statusFails % 30 === 0) console.log(`${TAG} não consegui atualizar a mensagem de estado: ${e.message}`);
    } finally { statusBusy = false; }
}

let statusTimer = null;
function startStatus() {
    if (!statusChannel() || statusTimer) return;
    setTimeout(() => updateStatusChannel(), 10000); // deixa o pvp carregar os jogadores primeiro
    statusTimer = setInterval(() => updateStatusChannel(), STATUS_EVERY);
}

on('onResourceStop', (resource) => {
    if (resource === RES && statusTimer) { clearInterval(statusTimer); statusTimer = null; }
});

// ---------------------------------------------------------------- gateway

const FATAL = { 4004: 'token inválido', 4010: 'shard inválido', 4011: 'precisa de shards', 4012: 'versão da API inválida', 4013: 'intents inválidos', 4014: 'intents não autorizados' };

let ws = null;
let seq = null;
let sessionId = null;
let resumeUrl = null;
let heartbeat = null;
let acked = true;
let retry = 0;
let stopped = false;
let registered = false;

function send(op, d) {
    if (ws && ws.readyState === 1) ws.send(JSON.stringify({ op, d }));
}

function stopHeartbeat() {
    if (heartbeat) clearInterval(heartbeat);
    heartbeat = null;
}

function connect() {
    if (stopped) return;
    const resuming = !!(sessionId && resumeUrl);
    const url = (resuming ? resumeUrl : 'wss://gateway.discord.gg') + '/?v=10&encoding=json';
    let socket;
    try { socket = new WebSocket(url); } catch (e) { return reconnect(`não consegui abrir a ligação (${e.message})`); }
    ws = socket;

    socket.onmessage = (ev) => {
        let msg;
        try { msg = JSON.parse(typeof ev.data === 'string' ? ev.data : Buffer.from(ev.data).toString()); } catch (e) { return; }
        if (msg.s != null) seq = msg.s;
        switch (msg.op) {
            case 10: { // Hello
                const every = msg.d.heartbeat_interval;
                stopHeartbeat();
                acked = true;
                setTimeout(() => send(1, seq), Math.floor(Math.random() * every));
                heartbeat = setInterval(() => {
                    if (!acked) { socket.close(4000); return; } // sem resposta: ligação morta, volta a ligar (resume)
                    acked = false;
                    send(1, seq);
                }, every);
                if (resuming) send(6, { token, session_id: sessionId, seq });
                else send(2, { token, intents: 0, properties: { os: 'linux', browser: 'clutch-pvp', device: 'clutch-pvp' } });
                break;
            }
            case 11: acked = true; break;
            case 1: send(1, seq); break;
            case 7: socket.close(4000); break; // o Discord pede para voltar a ligar
            case 9: // sessão inválida
                if (!msg.d) { sessionId = null; resumeUrl = null; seq = null; }
                setTimeout(() => socket.close(4000), 1000 + Math.random() * 4000);
                break;
            case 0:
                if (msg.t === 'READY') {
                    retry = 0;
                    sessionId = msg.d.session_id;
                    resumeUrl = msg.d.resume_gateway_url;
                    appId = (msg.d.application && msg.d.application.id) || msg.d.user.id;
                    console.log(`${TAG} ligado como ${msg.d.user.username}`);
                    if (!registered) {
                        registered = true;
                        registerCommands().catch((e) => { registered = false; console.log(`${TAG} não consegui registar os comandos: ${e.message}`); });
                    }
                } else if (msg.t === 'RESUMED') {
                    retry = 0;
                } else if (msg.t === 'INTERACTION_CREATE') {
                    onInteraction(msg.d).catch((e) => console.log(`${TAG} ${e && e.message}`));
                }
                break;
        }
    };

    socket.onclose = (ev) => {
        if (ws !== socket) return;
        stopHeartbeat();
        ws = null;
        if (FATAL[ev.code]) {
            stopped = true;
            console.log(`^1${TAG} o Discord fechou a ligação (${ev.code}: ${FATAL[ev.code]}); o /playtime fica desligado^7`);
            return;
        }
        if (ev.code === 1000 || ev.code === 1001) { sessionId = null; resumeUrl = null; }
        reconnect(`ligação fechada (${ev.code})`);
    };
    socket.onerror = () => {}; // o onclose trata de voltar a ligar
}

function reconnect(why) {
    if (stopped) return;
    retry = Math.min(retry + 1, 8);
    const wait = Math.min(60000, 1000 * 2 ** (retry - 1)) + Math.floor(Math.random() * 1000);
    if (retry >= 3) console.log(`${TAG} ${why}; volto a tentar em ${Math.round(wait / 1000)} s`);
    setTimeout(connect, wait);
}

on('onResourceStop', (resource) => {
    if (resource !== RES) return;
    stopped = true;
    stopHeartbeat();
    // Tira os handlers antes de fechar: o fecho da ligação acaba depois de o pvp já ter parado e, com os handlers
    // ainda lá, o Node chamava código de um resource que já não existe (suspeita dos crashes SEGV do FXServer a seguir
    // a "restart pvp", 20-21/12).
    const socket = ws;
    ws = null;
    if (socket) {
        socket.onmessage = null; socket.onclose = null; socket.onerror = null; socket.onopen = null;
        try { socket.close(1000); } catch (e) { /* já fechado */ }
    }
});

setTimeout(() => {
    token = GetConvar('discord:botToken', '');
    if (token && typeof fetch === 'function') startStatus(); // a mensagem de estado só precisa da API REST
    if (GetConvar('pvp_discord_comandos', '1') === '0') return console.log(`${TAG} comandos desligados (pvp_discord_comandos 0)`);
    if (!token) return console.log(`${TAG} falta a convar discord:botToken; o /playtime fica desligado`);
    if (typeof WebSocket !== 'function' || typeof fetch !== 'function') {
        return console.log(`^1${TAG} este FXServer não tem WebSocket/fetch no Node; o /playtime fica desligado^7`);
    }
    connect();
}, 2000);

// Para testes fora do FXServer (node): module.exports só existe aí.
if (typeof module !== 'undefined' && module.exports) {
    module.exports = { statusEmbed, playtimeCommand, jogadoresCommand, formatTime, clean, ruinaCommand, staffCommand, autocompleteChoices, isStaff, COMMANDS,
        torneioCommand, torneioChoices, bracketEmbed, teamsEmbed, tourneySub };
}
