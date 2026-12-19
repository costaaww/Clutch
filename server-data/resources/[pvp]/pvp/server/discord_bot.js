// Bot do Discord do Clutch (o mesmo da whitelist: convars só do servidor discord:botToken e discord:guildId).
// Liga-se ao gateway do Discord para receber os comandos de barra e responde pela API REST. Comandos:
//   /playtime                      → top 10 de tempo de jogo
//   /playtime utilizador:@alguém   → tempo de jogo de quem tem esse Discord ligado à FiveM
//   /playtime jogador:<texto>      → "#123"/"123" (ID do jogador), menção/ID do Discord, nome, ou "top"
//   /jogadores [lista:true]        → jogadores online / máximo, quantos no lobby, na fila, em partida e na Ruína
//   /ruina jogadores | points | item | curar | reviver | lobby | inventario   (só staff, server/ruin_staff.lua)
//   /staff aviso mensagem:<texto> | kick jogador:#N [motivo]                (só staff, server/admin.lua)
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
        { type: 1, name: 'kick', description: 'Expulsar um jogador ligado', options: [
            { type: 3, name: 'jogador', description: 'ID do jogador (#123)', required: true, autocomplete: true, max_length: 12 },
            { type: 3, name: 'motivo', description: 'Aparece ao jogador', required: false, max_length: 120 },
        ] },
    ],
}];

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
    if (sub === 'kick') {
        const res = global.exports[RES].staffKick(String(opts.jogador || ''), String(opts.motivo || ''), by);
        return res && res.ok ? staffBox(true, res.message) : staffBox(false, res && res.error);
    }
    return staffBox(false, 'Comando desconhecido.');
}

/** Sugestões enquanto se escreve: jogadores (da Ruína ou todos, no kick) e itens da Ruína. */
function autocompleteChoices(it) {
    if (!isStaff(it)) return [];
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

const STAFF_COMMANDS = { ruina: true, staff: true };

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
        else result = name === 'jogadores' ? jogadoresCommand(it.data.options) : await playtimeCommand(it.data.options);
        if (staff) console.log(`${TAG} /${name} ${subcommand(it).sub} por ${staffName(it)}`);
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
    if (ws) try { ws.close(1000); } catch (e) { /* já fechado */ }
});

setTimeout(() => {
    token = GetConvar('discord:botToken', '');
    if (GetConvar('pvp_discord_comandos', '1') === '0') return console.log(`${TAG} comandos desligados (pvp_discord_comandos 0)`);
    if (!token) return console.log(`${TAG} falta a convar discord:botToken; o /playtime fica desligado`);
    if (typeof WebSocket !== 'function' || typeof fetch !== 'function') {
        return console.log(`^1${TAG} este FXServer não tem WebSocket/fetch no Node; o /playtime fica desligado^7`);
    }
    connect();
}, 2000);

// Para testes fora do FXServer (node): module.exports só existe aí.
if (typeof module !== 'undefined' && module.exports) {
    module.exports = { playtimeCommand, jogadoresCommand, formatTime, clean, ruinaCommand, staffCommand, autocompleteChoices, isStaff, COMMANDS };
}
