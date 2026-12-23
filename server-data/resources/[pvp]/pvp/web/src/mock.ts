// Dados de exemplo para desenvolver a NUI no browser (npm run dev). Não são usados dentro do FiveM.
import { emitNui } from './hooks/useNui'
import type { FriendsData, GameState, LobbyOpen, Match, PassData, Rank, Result, ShopData, ShopItem, LoadoutWeapon } from './types'

// Os mesmos limites de shared/ranks.lua (sem divisões): o rank de exemplo sai sempre do MMR.
export const MOCK_RANKS = [
  { id: 'bronze', name: 'Bronze', color: '#c9824f', min: 0, max: 149 },
  { id: 'silver', name: 'Prata', color: '#b9c6d3', min: 150, max: 349 },
  { id: 'gold', name: 'Ouro', color: '#f2c14e', min: 350, max: 599 },
  { id: 'platinum', name: 'Platina', color: '#4fd1c5', min: 600, max: 899 },
  { id: 'diamond', name: 'Diamante', color: '#7b8cff', min: 900, max: 1249 },
  { id: 'emerald', name: 'Esmeralda', color: '#3ddc84', min: 1250, max: 1649 },
  { id: 'master', name: 'Mestre', color: '#d56bff', min: 1650 },
]
export const rankOf = (mmr: number): Rank => {
  const r = [...MOCK_RANKS].reverse().find(x => mmr >= x.min) ?? MOCK_RANKS[0]
  return r.max === undefined ? { ...r, mmr, progress: 1 } : { ...r, mmr, progress: (mmr - r.min) / (r.max + 1 - r.min), toNext: r.max + 1 - mmr }
}
/** Assinatura antiga dos exemplos: só o MMR conta. */
const rank = (_id: string, _name: string, _color: string, mmr: number, ..._rest: number[]): Rank => rankOf(mmr)


let data: LobbyOpen
const PREVIEW_SKIP_NAME = ['resultado', 'aba', 'emblemas'].some(k => new URLSearchParams(window.location.search).has(k))

/** Simula as respostas do servidor no browser: procura → partida → banimentos. */
const skin = (weapon: string, weaponLabel: string, theme: string, label: string, rarity: string, color: string, price: number, owned = false): ShopItem =>
  ({ id: `skin:${weapon}:${theme}`, category: 'weapon_skin', weapon, weaponLabel, label, rarity, color, price, owned, model: `w_vg_${weapon}_${theme}`, icon: `skins/icons/${weapon}_${theme}.webp` })

// VIPs (aba VIPs da Loja): no browser o 'Acesso Roupas' está ativo e os outros dois não.
const now = Math.floor(Date.now() / 1000)
const mockVip = {
  days: 30, maxDays: 365, now, clothes: now + 18 * 86400,
  tiers: [
    { id: 'clothes', label: 'Acesso Roupas', price: 1000, clothes: true, weapons: false, best: false, ends: now + 18 * 86400 },
    { id: 'weapons', label: 'Acesso Armas', price: 1000, clothes: false, weapons: true, best: false },
    { id: 'all', label: 'Acesso All', price: 1500, clothes: true, weapons: true, best: true },
  ],
} as { days: number; maxDays: number; now: number; clothes?: number; weapons?: number; tiers: { id: string; label: string; price: number; clothes: boolean; weapons: boolean; best: boolean; ends?: number }[] }

const mockShop: ShopData = {
  ok: true,
  coins: 0,
  daily: [
    skin('combatpdw', 'Combat PDW', 'boiler', 'Boiler Works', 'Épica', '#bd7bff', 5000),
    skin('specialcarbine_mk2', 'Carabina Especial MK2', 'coin', 'Insert Coin', 'Rara', '#5b9dff', 3500),
    skin('pistol50', 'Pistola .50', 'rally', 'Rally Sport', 'Incomum', '#58d878', 2000, true),
    skin('bullpuprifle', 'Bullpup Rifle', 'field', 'Field Worn', 'Comum', '#b9bec7', 1000),
  ],
  dailyEndsIn: 5 * 3600 + 12 * 60,
  bundle: {
    id: 'ember', label: 'Pacote Emberforge', discount: 0.3, price: 11200, fullPrice: 24000,
    items: [
      skin('assaultsmg', 'Assault SMG', 'ember', 'Emberforge', 'Lendária', '#ffb938', 8000, true),
      skin('bullpuprifle_mk2', 'Bullpup Rifle MK2', 'ember', 'Emberforge', 'Lendária', '#ffb938', 8000),
      skin('specialcarbine_mk2', 'Carabina Especial MK2', 'ember', 'Emberforge', 'Lendária', '#ffb938', 8000),
    ],
  },
  bundleEndsIn: 16 * 86400,
}

const mockRarities = [{ id: 'Common', label: 'Comum', color: '#b9bec7', price: 50, weight: 70 }, { id: 'Rare', label: 'Rara', color: '#5b9dff', price: 150, weight: 22 }, { id: 'Epic', label: 'Épica', color: '#bd7bff', price: 400, weight: 7 }, { id: 'Legendary', label: 'Lendária', color: '#ffb938', price: 1000, weight: 1 }]
const mockBoxes: { id: string; label: string; price: number; items: string[]; weights?: Record<string, number>; count: number; keys?: number }[] = [{ id: 'roupa', label: 'Caixa de roupa', price: 120, items: [] as string[], count: 2 }, { id: 'armas', label: 'Caixa de Armas', price: 300, items: ['skin:combatpdw:boiler', 'cloth:m:torso_1:4'], weights: { 'skin:combatpdw:boiler': 5, 'cloth:m:torso_1:4': 95 } as Record<string, number>, count: 1 }]
const mockEquipped: Record<string, string> = { assaultsmg: 'skin:assaultsmg:ember' }
// Loadout no browser: duas armas com acessórios (o jogo envia todas, de shared/loadout.lua).
const mockLoadout: LoadoutWeapon[] = [
  { id: 'pistol', label: 'Pistola', category: 'pistol', xp: 450, level: 2, from: 300, to: 700, equipped: { flash: 'flash' }, stats: { kills: 87, headshots: 31, hits: 612 }, slots: [
    { id: 'muzzle', label: 'Boca do cano', options: [{ id: 'supp', label: 'Silenciador', level: 6 }] },
    { id: 'mag', label: 'Carregador', options: [{ id: 'mag2', label: 'Carregador alargado', level: 4 }] },
    { id: 'flash', label: 'Lanterna', options: [{ id: 'flash', label: 'Lanterna', level: 2 }] },
  ] },
  { id: 'pistol50', label: 'Pistola .50', category: 'pistol', xp: 0, level: 1, from: 0, to: 300, equipped: {}, slots: [] },
  { id: 'assaultsmg', label: 'Assault SMG', category: 'primary', xp: 2900, level: 6, from: 2600, to: 3600, equipped: { sight: 'scope' }, slots: [
    { id: 'sight', label: 'Mira', options: [{ id: 'scope', label: 'Mira macro', level: 3 }] },
    { id: 'muzzle', label: 'Boca do cano', options: [{ id: 'supp', label: 'Silenciador', level: 7 }] },
    { id: 'mag', label: 'Carregador', options: [{ id: 'mag2', label: 'Carregador alargado', level: 5 }] },
    { id: 'flash', label: 'Lanterna', options: [{ id: 'flash', label: 'Lanterna', level: 2 }] },
  ] },
  { id: 'specialcarbine_mk2', label: 'Carabina Especial MK2', category: 'primary', xp: 9000, level: 10, from: 8000, equipped: {}, slots: [] },
  { id: 'knife', label: 'Faca', category: 'melee', xp: 120, level: 1, from: 0, to: 300, equipped: {}, slots: [] },
]
const mockPass: PassData = {
  ok: true, xp: 4350, level: 4, xpPerLevel: 1000, premium: false, premiumPrice: 1500, perks: { daily: 2, weekly: 2, weaponXp: 50 },
  season: { id: 2, name: 'Temporada 2', endsIn: 41 * 86400 },
  levels: Array.from({ length: 20 }, (_, i) => {
    const level = i + 1
    const item = level % 5 === 0 ? skin('pistol', 'Pistola', 'gala', 'Winter Gala', 'Lendária', '#ffb938', 8000) : null
    return {
      level, freeClaimed: level <= 2, premiumClaimed: false,
      free: level === 3 ? { crate: true, crateId: 'amberforge', label: 'Caixa Amberforge' } : level === 6 ? { item: 'sound:beep', label: 'Bip', sound: 'beep' } : level === 4 ? { item: 'cloth:m:pants_1:87', preview: 'cloth:m:pants_1:87', clothing: true, label: 'Blue Digital Cargo', slot: 'Calças', icon: '../../clothes/m_pants_1_87.webp', color: '#b9bec7', rarity: 'Comum' } : { coins: level === 20 ? 100 : level % 5 === 0 ? 75 : 25 },
      premium: level === 14 ? { item: 'cloth:m:torso_1:361', clothing: true, label: 'Panther Tour Jacket', slot: 'Casaco', icon: '../../clothes/m_torso_1_361.webp', color: '#bd7bff', rarity: 'Épica' } : item ? { item: item.id, label: item.label, weapon: item.weaponLabel, weaponId: item.weapon, model: item.model, icon: item.icon, color: item.color, rarity: item.rarity } : { coins: 100 },
    }
  }),
  challenges: {
    daily: [
      { id: 'd_kills', label: 'Faz 15 kills', goal: 15, progress: 9, completed: false, xp: 250 },
      { id: 'd_win', label: 'Ganha 1 partida', goal: 1, progress: 1, completed: true, claimed: false, xp: 300 },
      { id: 'd_hs', label: 'Faz 5 headshots', goal: 5, progress: 2, completed: false, xp: 250 },
      { id: 'd_pistol', label: 'Faz 5 kills com pistolas', goal: 5, progress: 5, completed: true, xp: 250, premium: true, locked: true },
    ],
    weekly: [
      { id: 'w_wins', label: 'Ganha 8 partidas', goal: 8, progress: 3, completed: false, xp: 1200, crate: 'Caixa Candy Rush', crateId: 'candyrush' },
      { id: 'w_mvp', label: 'Sê MVP 3 vezes', goal: 3, progress: 1, completed: false, xp: 1200 },
      { id: 'w_primary', label: 'Faz 80 kills com armas principais', goal: 80, progress: 44, completed: false, xp: 1000 },
    ],
  },
  dailyEndsIn: 7 * 3600, weeklyEndsIn: 3 * 86400 + 5 * 3600,
}
const mockFriends: FriendsData = {
  ok: true, max: 100,
  friends: [
    { pid: 18, name: 'Kaze', online: true, status: 'available' },
    { pid: 3, name: 'Vortex', online: true, status: 'in_match' },
    { pid: 44, name: 'Marta', online: false },
  ],
  incoming: [{ pid: 27, name: 'Nyx', online: true, status: 'available' }],
  outgoing: [],
  blocked: [{ pid: 66, name: 'Troll' }],
}

const mockAdmin = {
  ok: true,
  players: [
    { id: 1, pid: 1, name: 'Tomás', status: 'available', admin: true },
    { id: 12, pid: 2, name: 'Rafa', status: 'searching' },
    { id: 20, pid: 3, name: 'Vortex', status: 'in_match', match: 4 },
    { id: 21, pid: 8, name: 'Kira', status: 'in_match', match: 4 },
  ],
  matches: [{
    id: 4, mode: '1v1', map: 'Porto', round: 7, phase: 'live', score: { attackers: 4, defenders: 2 }, spectators: 0,
    players: [{ id: 20, name: 'Vortex', side: 'attackers', kills: 9, deaths: 3 }, { id: 21, name: 'Kira', side: 'defenders', kills: 3, deaths: 9 }],
  }],
  openReports: 2,
  bans: [
    { id: 3, pid: 66, name: 'Troll', reason: 'Batota (aimbot)', by: 'Tomás', created: now - 7200, status: 'active', idCount: 14, alts: 2 },
    { id: 2, pid: 71, name: 'Ruido', reason: 'Comportamento tóxico', by: 'Tomás', created: now - 600, expires: now + 82800, remaining: 82800, status: 'active' },
    { id: 1, pid: 71, name: 'Ruido', reason: 'Spam no chat', by: 'Rafa', created: now - 864000, expires: now - 777600, status: 'expired' },
  ] as Record<string, unknown>[],
  reports: [
    { id: 9, kind: 'anticheat', reason: 'Tiros rejeitados: 5', details: '• dano depois de morrer\n• dano depois de sair da partida', match: '5v5 · Porto · id 4 · ronda 7', status: 'open', created: now - 300, target: { pid: 3, name: 'Vortex' } },
    { id: 8, kind: 'player', reason: 'Batota', details: 'acerta tudo na cabeça através das paredes', match: '1v1 · Porto · id 3', status: 'open', created: now - 1800, target: { pid: 3, name: 'Vortex' }, reporter: { pid: 2, name: 'Rafa' } },
    { id: 5, kind: 'player', reason: 'Comportamento tóxico', details: '', status: 'closed', created: now - 90000, handledAt: now - 86000, handledBy: 'Tomás', banned: true, target: { pid: 71, name: 'Ruido' }, reporter: { pid: 8, name: 'Kira' } },
  ] as Record<string, unknown>[],}

export function mockRun(event: string, payload: Record<string, unknown>): Result {
  if (event === 'party:voice') {
    data.party = { ...data.party, members: data.party.members.map(m => (m.id === data.selfId ? { ...m, voice: payload.on === true } : m)) }
    emitNui('party:update', data.party)
    return { ok: true }
  } else if (event === 'party:chat') {
    emitNui('party:chat', { id: data.selfId, pid: 1, name: data.profile.name, text: payload.text })
    setTimeout(() => emitNui('party:chat', { id: 12, pid: 2, name: 'Rafa', text: 'bora! 🔥' }), 900)
    return { ok: true }
  } else if (event === 'challenges:get') {
    return { ok: true, daily: [...mockPass.challenges.daily], endsIn: mockPass.dailyEndsIn } as Result
  } else if (event === 'pass:get') {
    return mockPass as Result
  } else if (event === 'pass:claim') {
    const l = mockPass.levels[(payload.level as number) - 1]
    if (payload.track === 'premium' && !mockPass.premium) return { ok: false, error: 'Esta recompensa é do passe premium.' }
    if (payload.track === 'free') l.freeClaimed = true
    else l.premiumClaimed = true
    return { ok: true, message: 'Recompensa recebida!' }
  } else if (event === 'pass:buy') {
    mockPass.premium = true
    return { ok: true, message: 'Passe premium ativado!' }
  } else if (event === 'friends:get') {
    return mockFriends as Result
  } else if (event === 'friends:respond') {
    const f = mockFriends.incoming.find(x => x.pid === payload.pid)!
    mockFriends.incoming = mockFriends.incoming.filter(x => x !== f)
    if (payload.accept) mockFriends.friends = [...mockFriends.friends, f]
    return { ok: true }
  } else if (event === 'friends:remove') {
    mockFriends.friends = mockFriends.friends.filter(x => x.pid !== payload.pid)
    mockFriends.outgoing = mockFriends.outgoing.filter(x => x.pid !== payload.pid)
    return { ok: true }
  } else if (event === 'friends:add') {
    mockFriends.outgoing = [...mockFriends.outgoing, { pid: payload.pid as number, name: `Jogador #${payload.pid}`, online: false }]
    return { ok: true, message: `Pedido de amizade enviado a Jogador #${payload.pid}.` }
  } else if (event === 'friends:block') {
    const f = [...mockFriends.friends, ...mockFriends.incoming].find(x => x.pid === payload.pid)!
    mockFriends.friends = mockFriends.friends.filter(x => x !== f)
    mockFriends.incoming = mockFriends.incoming.filter(x => x !== f)
    mockFriends.blocked = [{ pid: f.pid, name: f.name }, ...mockFriends.blocked]
    return { ok: true, message: `${f.name} foi bloqueado.` }
  } else if (event === 'friends:unblock') {
    mockFriends.blocked = mockFriends.blocked.filter(x => x.pid !== payload.pid)
    return { ok: true }
  } else if (event === 'inventory:get') {
    const owned = mockShop.daily.filter(s => s.owned).concat(mockShop.bundle.items.slice(0, 1))
    return { ok: true, skins: owned.map(s => ({ ...s, rarityId: 'Epic' })), rarities: mockRarities,
      sounds: [{ id: 'perfect', label: 'Perfeito' }, { id: 'beep', label: 'Bip' }], soundId: 'perfect', counts: { [owned[0]?.id ?? '']: 3 }, boxes: mockBoxes, howToEarn: ['Desafios diários e semanais', 'Passe de batalha (grátis e premium)', 'Oferecidas pela staff em eventos'], catalog: Object.fromEntries(mockShop.daily.map(s => [s.id, { ...s, rarityId: 'Rare' }])) } as Result
  } else if (event === 'inventory:useSound') {
    return { ok: true, settings: { killSound: true, killSoundId: String(payload.id), language: 'pt', weather: 'EXTRASUNNY', hour: 12, friendRequests: true, boostFps: false, hitmarker: true, killName: true, radioVolume: 60, radioClicks: true } } as Result
  } else if (event === 'code:redeem') {
    if (String(payload.code).trim().toLowerCase() !== 'abertura') return { ok: false, error: 'Código inválido.' }
    const box = mockBoxes.find(b => b.id === 'amberforge') ?? mockBoxes[0]
    box.count = (box.count ?? 0) + 5
    box.keys = (box.keys ?? 0) + 5
    return { ok: true, message: 'Código ativado: recebeste 5 caixas (Caixa Amberforge) e 5 chaves grátis.' }
  } else if (event === 'inventory:openBox') {
    const box = mockBoxes.find(b => b.id === payload.id)!
    box.count -= 1 // abrir é grátis (como no servidor)
    return { ok: true, id: 'cloth:m:torso_1:4', rarity: 'Rare', count: 2, result: 'Caixa aberta: recebeste Casaco 4 (Rara).' } as Result
  } else if (event === 'admin:store') {
    const rar = [{ id: 'Common', label: 'Comum', color: '#b9bec7', price: 1000 }, { id: 'Rare', label: 'Rara', color: '#5b9dff', price: 3500 }, { id: 'Epic', label: 'Épica', color: '#bd7bff', price: 5000 }]
    return { ok: true, message: payload.action === 'get' ? undefined : 'Loja atualizada.', today: '2026-12-17', bundleNow: 'sunken',
      bundles: [{ id: 'sunken', label: 'Pacote Sunken', discount: 25, items: ['skin:pistol:sunken', 'skin:pistol50:sunken'] }, { id: 'ember', label: 'Pacote Emberforge', discount: 30, items: ['skin:assaultsmg:ember'], start: '2027-01-01' }],
      packs: [{ id: 'urbano', label: 'Pacote Urbano', price: 300, m: [['torso_1', 57]], f: [['torso_1', 60]] }],
      crates: mockBoxes.map(({ count: _c, ...c }) => c),
      skins: [{ id: 'skin:pistol:sunken', weapon: 'Pistola', label: 'Sunken', rarity: 'Rare' }, { id: 'skin:pistol50:sunken', weapon: 'Pistola .50', label: 'Sunken', rarity: 'Rare' }, { id: 'skin:assaultsmg:ember', weapon: 'SMG de Assalto', label: 'Emberforge', rarity: 'Epic' }, { id: 'skin:advancedrifle:gala', weapon: 'Rifle Avançado', label: 'Gala', rarity: 'Epic', passOnly: true }],
      skinRarities: rar, clothRarities: mockRarities, clothRarity: { 'cloth:m:torso_1:57': 'Epic' },
      slots: [{ key: 'torso_1', label: 'Casaco' }, { key: 'pants_1', label: 'Calças' }, { key: 'mask_1', label: 'Máscara' }],
      list: { m: { torso_1: [0, 4, 57, 111], pants_1: [0, 14], mask_1: [0, 52] }, f: { torso_1: [0, 60], pants_1: [0, 23], mask_1: [0, 52] } } } as Result
  } else if (event === 'admin:get') {
    const q = (k: string) => String(payload[k] ?? '').toLowerCase()
    const match = (o: unknown, s: string) => !s || JSON.stringify(o).toLowerCase().includes(s)
    return { ...mockAdmin, bans: mockAdmin.bans.filter(b => match(b, q('bans'))), reports: mockAdmin.reports.filter(r => match(r, q('reports'))) } as Result
  } else if (event === 'admin:ban') {
    mockAdmin.bans = [{ id: Date.now(), pid: payload.pid, name: `Jogador #${payload.pid}`, reason: payload.reason || 'Sem motivo', by: 'Tomás', created: now, status: 'active',
      expires: (payload.hours as number) ? now + (payload.hours as number) * 3600 : undefined, remaining: (payload.hours as number) * 3600 }, ...mockAdmin.bans]
    return { ok: true, message: `Jogador #${payload.pid} foi banido.` }
  } else if (event === 'admin:unban') {
    mockAdmin.bans = mockAdmin.bans.map(b => (b.pid === payload.pid && b.status === 'active' ? { ...b, status: 'revoked', unbannedBy: 'Tomás', unbannedAt: now } : b))
    return { ok: true, message: 'Desbanido.' }
  } else if (event === 'admin:closeReport') {
    mockAdmin.reports = mockAdmin.reports.map(r => (r.id === payload.id ? { ...r, status: 'closed', handledBy: 'Tomás', handledAt: now } : r))
    mockAdmin.openReports--
    return { ok: true, message: 'Report marcado como resolvido.' }
  } else if (event === 'admin:kick' || event === 'admin:endMatch' || event === 'admin:spectate' || event === 'admin:leaveLobby') {
    return { ok: true }
  } else if (event === 'report') {
    return { ok: true, message: 'Report enviado. Obrigado!' }
  }
  if (event === 'mm:start' && payload.mode === 'torneio') { // fila do torneio: fica à espera (quem emparelha é o bracket)
    emitNui('party:update', { ...data.party, queue: { mode: 'torneio', elapsed: 0 } })
    return { ok: true }
  }
  if (event === 'mm:start') {
    emitNui('party:update', { ...data.party, queue: { mode: payload.mode, elapsed: 0 } })
    emitNui('mm:counts', { [payload.mode as string]: 3 })
    setTimeout(() => {
      emitNui('party:update', data.party)
      const total = mockMatch.teams.attackers.length + mockMatch.teams.defenders.length
      mockAccept = { ...mockMatch, phase: 'accept', accepted: 0, total, meAccepted: false, acceptTime: 12, timeLeft: 12 }
      mockAcceptEnd = Date.now() + 12000
      emitNui('match:update', mockAccept)
      // Os outros jogadores vão aceitando; quando todos (incluindo eu) aceitam, começa o sorteio.
      const others = setInterval(() => {
        if (!mockAccept) return clearInterval(others)
        const othersDone = mockAccept.accepted! - (mockAccept.meAccepted ? 1 : 0)
        if (othersDone < total - 1) mockAccept = { ...mockAccept, accepted: mockAccept.accepted! + 1 }
        mockAcceptPush()
      }, 700)
    }, 3000)
  } else if (event === 'match:accept') {
    if (mockAccept && !mockAccept.meAccepted) { mockAccept = { ...mockAccept, meAccepted: true, accepted: mockAccept.accepted! + 1 }; mockAcceptPush() }
  } else if (event === 'match:decline') {
    mockAccept = null
    emitNui('match:ended', null)
    return { ok: true, message: 'Não aceitaste a partida. Saíste da fila.' }
  } else if (event === 'mm:cancel') {
    emitNui('party:update', data.party)
  } else if (event === 'match:ban') {
    // Voto (até 2 por jogador); um colega (id 4) vota no mesmo. Com 2 votos meus, bane o mais votado e a outra equipa bane.
    const me = 1
    let maps = mockMatch.maps.map(m => {
      if (m.id !== payload.map) return m
      const votes = m.votes ?? []
      return { ...m, votes: votes.includes(me) ? votes.filter(v => v !== me) : [...votes, me, ...(votes.includes(4) ? [] : [4])] }
    })
    const used = maps.filter(m => m.votes?.includes(me)).length
    if (used > 2) return { ok: false, error: 'Já usaste os teus 2 votos.' }
    mockMatch = { ...mockMatch, maps }
    emitNui('match:update', mockMatch)
    if (used === 2) setTimeout(() => {
      // A minha equipa bane os 2 mais votados; a outra ronda (adversária) bane mais 2 e sobra 1.
      const top = [...mockMatch.maps].filter(m => !m.bannedBy).sort((a, b) => (b.votes?.length ?? 0) - (a.votes?.length ?? 0)).slice(0, 2).map(m => m.id)
      maps = mockMatch.maps.map(m => ({ ...m, votes: undefined, bannedBy: top.includes(m.id) ? mockMatch.myTeam : m.bannedBy }))
      const rest = maps.filter(m => !m.bannedBy).slice(0, 2).map(m => m.id)
      maps = maps.map(m => (rest.includes(m.id) ? { ...m, bannedBy: 'defenders' as const } : m))
      const left = maps.filter(m => !m.bannedBy)
      mockMatch = { ...mockMatch, maps, phase: 'ready', turn: undefined, map: left[0].id, timeLeft: 6, turnsDone: 2 }
      emitNui('match:update', mockMatch)
      if (left.length <= 1) setTimeout(startMockGame, 6000)
    }, 1200)
  } else if (event === 'tournament:get') {
    return mockTournament() as Result
  } else if (event === 'tournament:watch') {
    setTimeout(mockSpectate, 300)
    return { ok: true }
  } else if (event === 'ranking:get') {
    const names = ['Nyx', 'Vortex', 'Kaze', 'Sara', 'Duarte', 'Miguel', 'Rafa', 'Inês', 'Leo', 'Bruno', 'Marta', 'Zé', 'Hugo', 'Rita']
    const top = names.map((name, i) => {
      const mmr = 1980 - i * 118
      const tier = mmr >= 2800 ? ['master', 'Mestre', '#d05cff'] : mmr >= 2400 ? ['emerald', 'Esmeralda', '#34d17d'] : mmr >= 2000 ? ['diamond', 'Diamante', '#7d8cff'] : ['platinum', 'Platina', '#46c1c4']
      return { position: i + 1, name, mmr, wins: 60 - i * 3, losses: 20 + i, rank: rank(tier[0], tier[1], tier[2], mmr, 1 + (i % 3), 0.5) }
    })
    return { ok: true, top, me: { ...top[0], position: 87, name: 'Tomás', mmr: data.profile.mmr, rank: rankOf(data.profile.mmr), self: true }, profile: data.profile, season: { id: 2, name: 'Temporada 2', endsIn: 41 * 86400 } } as Result
  } else if (event === 'loadout:get') {
    return { ok: true, weapons: mockLoadout, maxLevel: 10 } as Result
  } else if (event === 'tournament:rename') { // mudar o nome da equipa (no jogo o servidor valida e grava)
    const nome = String(payload.nome ?? '').trim().replace(/\s+/g, ' ')
    if (nome.length < 3 || nome.length > 24) return { ok: false, error: 'O nome tem de ter entre 3 e 24 caracteres.' }
    return { ok: true, message: `A tua equipa chama-se agora ${nome}.` }
  } else if (event === 'tournament:stats') { // Estatísticas do torneio (só staff): dados de exemplo
    const P = (name: string, teamName: string, matches: number, wins: number, kills: number, deaths: number, assists: number, headshots: number, damage: number, mvps: number) =>
      ({ name, teamName, matches, wins, kills, deaths, assists, headshots, damage, mvps, kd: Math.round((kills / Math.max(1, deaths)) * 100) / 100,
        hsPct: kills ? Math.round((headshots / kills) * 100) : 0, avgDamage: Math.round(damage / matches) })
    const players = [P('Nyx', 'Clutch Kings', 3, 2, 31, 14, 6, 17, 4210, 2), P('Vortex', 'Clutch Kings', 3, 2, 22, 17, 9, 8, 3330, 1),
      P('Leo', 'Flick Masters', 2, 1, 19, 11, 3, 12, 2650, 1), P('Bruno', 'Flick Masters', 2, 1, 11, 15, 7, 3, 1980, 0),
      P('Kaze', 'Headhunters', 2, 1, 16, 9, 4, 9, 2240, 1), P('Sara', 'Headhunters', 2, 1, 9, 12, 8, 2, 1500, 0),
      P('Duarte', 'Os Brabos', 1, 0, 7, 8, 1, 4, 1010, 0), P('Miguel', 'Os Brabos', 1, 0, 3, 9, 2, 1, 640, 0)]
    const by = (f: keyof typeof players[number], min?: (p: typeof players[number]) => boolean) => [...players].filter(min ?? (() => true)).sort((a, b) => (b[f] as number) - (a[f] as number)).slice(0, 5)
    return { ok: true, stats: { tournament: 'Clutch PvP · Torneio Oficial 2v2', players, kdMin: 2, hsMin: 10,
      teams: [{ id: 1, name: 'Clutch Kings', kills: 53, deaths: 31, kd: 1.71 }, { id: 2, name: 'Flick Masters', kills: 30, deaths: 26, kd: 1.15 }],
      tops: { kills: by('kills'), kd: by('kd', p => p.matches >= 2), headshots: by('headshots'), hsPct: by('hsPct', p => p.kills >= 10), damage: by('damage'), mvps: by('mvps', p => p.mvps > 0) } } } as Result
  } else if (event === 'tournament:loadoutGet') { // Loadout do torneio: armas do torneio, tudo desbloqueado
    const ids = ['pistol50', 'specialcarbine', 'bullpuprifle', 'specialcarbine_mk2', 'bullpuprifle_mk2', 'advancedrifle']
    const labels: Record<string, string> = { pistol50: 'Pistola .50', specialcarbine: 'Carabina Especial', bullpuprifle: 'Bullpup Rifle',
      specialcarbine_mk2: 'Carabina Especial MK2', bullpuprifle_mk2: 'Bullpup Rifle MK2', advancedrifle: 'Espingarda Avançada' }
    const base = mockLoadout.find(w => w.slots.length > 0)
    const weapons = ids.map(id => {
      const own = mockLoadout.find(w => w.id === id)
      const slots = (own?.slots.length ? own.slots : base?.slots ?? []).map(s => ({ ...s, options: s.options.map(o => ({ ...o, level: 1 })) }))
      return { id, label: labels[id], category: id === 'pistol50' ? 'pistol' : 'primary', xp: 8000, level: 10, from: 8000, slots, equipped: mockTourLoadout[id] ?? {} }
    })
    const skins = [...mockShop.daily, ...mockShop.bundle.items].filter(i => ids.includes(String(i.weapon))).map(i => ({ ...i, owned: true }))
    return { ok: true, weapons, maxLevel: 10, skins, equipped: mockTourSkins } as Result
  } else if (event === 'tournament:loadoutAttach') {
    const e = { ...(mockTourLoadout[payload.weapon as string] ?? {}) }
    if (payload.attachment) e[payload.slot as string] = payload.attachment as string
    else delete e[payload.slot as string]
    mockTourLoadout[payload.weapon as string] = e
    return { ok: true, equipped: e } as Result
  } else if (event === 'tournament:loadoutSkin') {
    if (payload.item) mockTourSkins[payload.weapon as string] = payload.item as string
    else delete mockTourSkins[payload.weapon as string]
    return { ok: true, message: payload.item ? 'Skin equipada.' : 'Skin removida.', equipped: { ...mockTourSkins } } as Result
  } else if (event === 'loadout:attach') {
    const w = mockLoadout.find(x => x.id === payload.weapon)!
    w.equipped = { ...w.equipped }
    if (payload.attachment) w.equipped[payload.slot as string] = payload.attachment as string
    else delete w.equipped[payload.slot as string]
    return { ok: true, equipped: w.equipped } as Result
  } else if (event === 'wardrobe:get') {
    const extra = [skin('assaultsmg', 'Assault SMG', 'rally', 'Rally Sport', 'Incomum', '#58d878', 2000), skin('assaultsmg', 'Assault SMG', 'sunken', 'Sunken', 'Rara', '#5b9dff', 3500)]
    const skins = [...mockShop.daily, ...mockShop.bundle.items, ...extra].filter((i, n, all) => all.findIndex(x => x.id === i.id) === n)
    return { ok: true, skins, equipped: mockEquipped } as Result
  } else if (event === 'wardrobe:equip') {
    if (payload.item) mockEquipped[payload.weapon as string] = payload.item as string
    else delete mockEquipped[payload.weapon as string]
    return { ok: true, message: payload.item ? 'Pintura equipada.' : 'Pintura removida.', equipped: { ...mockEquipped } } as Result
  } else if (event === 'wardrobe:preview') {
    const limits: Record<string, [number, number]> = {}
    for (const s of data.wardrobe) for (const f of s.fields) limits[f.key] = f.kind === 'prop' ? [-1, 20] : f.kind === 'gloves' ? [0, 11] : f.names ? [0, 1] : f.step ? [0, 100] : s.id === 'face' ? [-10, 10] : f.key === 'beard_2' ? [0, 10] : [0, 30]
    // Valores de exemplo para a pré-visualização (o jogo lê-os do PED).
    const demo: Record<string, number> = { dad: 12, mom: 21, face_md_weight: 60, skin_md_weight: 40, eye_color: 3, nose_1: 3, nose_2: -2, nose_4: 5, eyebrows_5: -4, cheeks_1: 2, lip_thickness: -3, jaw_1: 6, chin_2: -5, hair_1: 14, hair_color_1: 2, eyebrows_1: 4, beard_1: 10, beard_2: 7 }
    const given = payload.skin as Record<string, number>
    for (const [k, v] of Object.entries(demo)) if (given[k] === undefined) given[k] = v
    return { ok: true, skin: { ...(payload.skin as object), gloves: (payload.skin as Record<string, number>).gloves ?? 0 }, limits } as Result
  } else if (event === 'clothing:get') {
    return { ok: true, sex: 'm', vip: mockVip.clothes, packs: [{ id: 'urbano', label: 'Pacote Urbano', price: 250, fullPrice: 300, items: ['cloth:m:torso_1:3', 'cloth:m:pants_1:6', 'cloth:m:torso_1:9'], owned: false }, { id: 'tatico', label: 'Pacote Tático', price: 450, fullPrice: 450, items: ['cloth:m:torso_1:7', 'cloth:m:pants_1:9'], owned: false }], list: { m: { torso_1: [0, 2, 3, 4, 7, 9, 38], pants_1: [0, 5, 6, 9] } }, owned: ['cloth:m:torso_1:3', 'cloth:m:pants_1:5'], daily: ['cloth:m:torso_1:2', 'cloth:m:torso_1:4', 'cloth:m:pants_1:5', 'cloth:f:torso_1:24', 'cloth:m:torso_1:38', 'cloth:m:pants_1:9', 'cloth:m:torso_1:9', 'cloth:m:pants_1:6'], dailyEndsIn: 30000, rarity: { 'cloth:m:torso_1:7': 'Legendary', 'cloth:m:torso_1:4': 'Epic', 'cloth:m:torso_1:2': 'Rare' },
      slots: ['torso_1', 'tshirt_1', 'arms', 'pants_1', 'shoes_1', 'mask_1', 'chain_1', 'gloves'].map(key => ({ key, free: key === 'arms' })).concat(['helmet_1', 'glasses_1'].map(key => ({ key, free: false, prop: true }))),
      rarities: [{ id: 'Common', label: 'Comum', color: '#b9bec7', price: 50 }, { id: 'Rare', label: 'Rara', color: '#5b9dff', price: 150 }, { id: 'Epic', label: 'Épica', color: '#bd7bff', price: 400 }, { id: 'Legendary', label: 'Lendária', color: '#ffb938', price: 1000 }] } as Result
  } else if (event === 'clothing:buy') {
    return { ok: true, message: 'Compraste a peça.' } as Result
  } else if (event === 'wardrobe:saveSkin') {
    return { ok: true, message: 'Personagem guardado.' } as Result
  } else if (event === 'clothing:buyPack') {
    return { ok: true, message: 'Compraste o pacote.', coins: data.profile.coins } as Result
  } else if (event === 'clothing:buyCrate') {
    data.profile.coins -= 120
    return { ok: true, result: 'Caixa de roupa: recebeste Casaco 7 (Lendária).', coins: data.profile.coins, id: 'cloth:m:torso_1:7' } as Result
  } else if (event === 'tebex:redeem') {
    // Teste no browser: ...-used = já entregue, ...-refund = reembolsada, ...-wait = por pagar; o resto dá 1100 Coins.
    const code = String(payload.code ?? '')
    if (code.endsWith('-used')) return { ok: false, error: 'Este código já foi entregue.' }
    if (code.endsWith('-refund')) return { ok: false, error: 'Esta compra foi reembolsada ou cancelada.' }
    if (code.endsWith('-wait')) return { ok: false, error: 'Este pagamento ainda não está concluído na Tebex. Tenta daqui a uns minutos.' }
    return { ok: true, message: 'Código resgatado: recebeste 1100 Coins.', coins: 3550 } as Result
  } else if (event === 'vip:offer') {
    const pids = ['cloth:m:torso_1:2', 'cloth:m:torso_1:4', 'cloth:m:torso_1:7', 'cloth:m:torso_1:9', 'cloth:m:pants_1:5', 'cloth:m:pants_1:6', 'cloth:m:pants_1:9', 'cloth:m:torso_1:38', 'cloth:m:torso_1:3', 'cloth:m:shoes_1:7']
    const colors = ['#b9bec7', '#58d878', '#5b9dff', '#bd7bff', '#ffb938']
    const skins = ['advancedrifle_boiler', 'advancedrifle_coin', 'advancedrifle_gala', 'assaultsmg_ember', 'assaultsmg_field', 'assaultsmg_rally', 'assaultsmg_sunken', 'advancedrifle_heirloom']
    return { ok: true, vip: mockVip, showcase: { clothes: pids.map((id, i) => ({ id, color: colors[i % 5] })), skins: skins.map((s, i) => ({ icon: `skins/icons/${s}.webp`, color: colors[(i + 2) % 5] })) } } as Result
  } else if (event === 'vip:get') {
    return { ok: true, vip: mockVip } as Result
  } else if (event === 'vip:buy') {
    const tier = mockVip.tiers.find(x => x.id === payload.tier)
    if (!tier) return { ok: false, error: 'Item não encontrado.' }
    tier.ends = Math.max(tier.ends ?? now, now) + 30 * 86400
    if (tier.clothes) mockVip.clothes = Math.max(mockVip.clothes ?? 0, tier.ends)
    if (tier.weapons) mockVip.weapons = Math.max(mockVip.weapons ?? 0, tier.ends)
    return { ok: true, message: `${tier.label} ativo.`, vip: mockVip } as Result
  } else if (event === 'shop:get') {
    return mockShop as Result
  } else if (event === 'shop:buy') {
    const all = [...mockShop.daily, ...mockShop.bundle.items]
    const bought = payload.bundle ? mockShop.bundle.items.filter(i => !i.owned) : all.filter(i => i.id === payload.item).slice(0, 1)
    data.profile.coins -= payload.bundle ? mockShop.bundle.price : bought[0].price
    for (const item of bought) for (const i of all) if (i.id === item.id) i.owned = true
    const missing = mockShop.bundle.items.filter(i => !i.owned).reduce((s, i) => s + i.price, 0)
    mockShop.bundle.fullPrice = missing
    mockShop.bundle.price = Math.floor((missing * (1 - mockShop.bundle.discount)) / 50) * 50
    return { ok: true, message: 'Compra concluída.', coins: data.profile.coins } as Result
  } else if (event === 'challenges:claim') {
    // cópia nova (como no jogo, onde cada resposta é um objeto novo): a linha só muda depois de recarregar a lista
    for (const list of Object.values(mockPass.challenges)) list.forEach((c, i) => { if (c.id === payload.id) list[i] = { ...c, claimed: true } })
    return { ok: true, message: 'Recompensa resgatada!' } as Result
  } else if (event === 'settings:save') {
    return { ok: true, settings: payload } as Result
  } else if (event === 'game:buy' && payload.item) {
    const it = mockGame.items.find(i => i.id === payload.item)!
    if (it.count >= it.max) return { ok: false, error: `Já tens o máximo de ${it.label.toLowerCase()}.` }
    if (it.price > mockGame.economy.money) return { ok: false, error: 'Não tens dinheiro suficiente.' }
    mockGame = {
      ...mockGame,
      economy: { ...mockGame.economy, money: mockGame.economy.money - it.price },
      items: mockGame.items.map(i => (i === it ? { ...i, count: i.count + 1, sellable: i.sellable + 1 } : i)),
    }
    emitNui('game:state', mockGame)
  } else if (event === 'game:sell' && payload.item) {
    const it = mockGame.items.find(i => i.id === payload.item)!
    mockGame = { ...mockGame, economy: { ...mockGame.economy, money: mockGame.economy.money + it.price },
      items: mockGame.items.map(i => (i === it ? { ...i, count: i.count - 1, sellable: i.sellable - 1 } : i)) }
    emitNui('game:state', mockGame)
  } else if (event === 'game:sell') {
    const eco = mockGame.economy
    const w = eco.catalog.find(c => c.id === payload.weapon)!
    mockGame = { ...mockGame, economy: { ...eco, money: eco.money + w.price, [w.category]: w.category === 'pistol' ? 'pistol' : undefined, sellable: { ...eco.sellable, [w.category]: false } } }
    emitNui('game:state', mockGame)
  } else if (event === 'game:buy' && mockGame.tournament) { // torneio: escolher a arma (sem dinheiro)
    mockGame = { ...mockGame, economy: { ...mockGame.economy, choice: String(payload.weapon), primary: String(payload.weapon) } }
    emitNui('game:state', mockGame)
  } else if (event === 'game:buy') {
    const eco = mockGame.economy
    const w = eco.catalog.find(c => c.id === payload.weapon)!
    if (w.price > eco.money) return { ok: false, error: 'Não tens dinheiro suficiente.' }
    mockGame = { ...mockGame, economy: { ...eco, money: eco.money - w.price, [w.category]: w.id, sellable: { ...eco.sellable, [w.category]: w.price > 0 } } }
    emitNui('game:state', mockGame)
  }
  return { ok: true }
}

let mockGame: GameState

/** Partida simulada: ronda 3 (fase de compra, B abre o menu) → combate com kills → resultado no lobby. */
function startMockGame() {
  const player = (id: number, name: string, k: number) => ({ id, name, avatar: id % 2 ? 'https://cdn.discordapp.com/embed/avatars/' + (id % 6) + '.png' : undefined, alive: true, kills: k, deaths: 1, assists: 0, money: 1900 + k * 400 })
  mockGame = {
    mode: '5v5', map: 'Pedreira', round: 3, roundsToWin: 10, phase: 'buy', timeLeft: 6, deadline: 0,
    score: { attackers: 1, defenders: 1 }, myTeam: 'attackers',
    teams: {
      attackers: [player(1, 'Tomás', 3), player(12, 'Rafa', 2), player(15, 'Inês', 1), player(4, 'Kaze', 0), player(20, 'Leo', 1)],
      defenders: ['Nyx', 'Vortex', 'Duarte', 'Sara', 'Miguel'].map((n, i) => player(30 + i, n, i % 3)),
    },
    economy: {
      money: 3100, nextMin: 5000, pistol: 'pistol', canBuy: true, sellable: { primary: false, pistol: false },
      catalog: ([
        ['pistol', 'Pistola', 'pistol', 0], ['pistol50', 'Pistola .50', 'pistol', 700], ['combatpdw', 'Combat PDW', 'primary', 1600],
        ['assaultsmg', 'Assault SMG', 'primary', 1900], ['bullpuprifle', 'Bullpup Rifle', 'primary', 2500],
        ['specialcarbine', 'Carabina Especial', 'primary', 2900], ['bullpuprifle_mk2', 'Bullpup Rifle MK2', 'primary', 3100],
        ['specialcarbine_mk2', 'Carabina Especial MK2', 'primary', 3300],
      ] as const).map(([id, label, category, price]) => ({ id, label, category, price })),
    },
    items: [
      { id: 'adrenaline', label: 'Adrenalina', key: '3', count: 0, price: 200, max: 2, sellable: 0 },
      { id: 'vest', label: 'Colete', key: '4', count: 0, price: 1000, max: 1, sellable: 0 },
      { id: 'medkit', label: 'Medkit', key: '5', count: 0, price: 400, max: 1, sellable: 0 },
    ],
  }
  emitNui('match:ended')
  emitNui('lobby:close')
  emitNui('game:state', mockGame)

  setTimeout(() => {
    const defenders = mockGame.teams.defenders.map((p, i) => (i < 2 ? { ...p, alive: false } : p))
    emitNui('game:buy', false)
    mockGame = { ...mockGame, phase: 'live', timeLeft: 120, teams: { ...mockGame.teams, defenders }, economy: { ...mockGame.economy, canBuy: false } }
    emitNui('game:state', mockGame)
    emitNui('game:kill', { killer: 'Tomás', killerSide: 'attackers', victim: 'Nyx', victimSide: 'defenders', weapon: 'Carabina Especial', headshot: true, mine: true })
    emitNui('game:kill', { victim: 'Kaze', victimSide: 'defenders' })
    emitNui('game:kill', { killer: 'Rafa', killerSide: 'attackers', victim: 'Vortex', victimSide: 'defenders', weapon: 'Combat PDW' })
    emitNui('game:zone', true)
    emitNui('game:stormClosing', true)
    emitNui('game:slot', mockGame.economy.primary ? 'primary' : 'pistol')
    emitNui('game:vitals', { hp: 74, armour: 50, clip: 23, reserve: 90 })
  }, 20000)

  setTimeout(() => {
    emitNui('game:zone', false)
    emitNui('game:end')
    emitNui('lobby:open', data)
    emitNui('game:result', {
      won: true, winner: 'attackers', myTeam: 'attackers', score: { attackers: 10, defenders: 7 }, map: 'Pedreira', mode: '5v5',
      mmrBefore: 1340, mmrAfter: 1372, rank: { ...rank('gold', 'Ouro', '#e6b84a', 1372, 2, 0.55), toNext: 95 },
      mmrLines: [{ label: 'Vitória', value: 25 }, { label: 'Abates ({0})', arg: 7, value: 7 }, { label: 'MVP da partida', value: 3 }, { label: 'Limite do bónus ({0})', arg: 8, value: -2 }],
      stats: { kills: 7, deaths: 3, assists: 2, headshots: 4, damage: 912, mvp: true }, xp: 250,
      // Pré-visualização: window.__mockDrops = n (por omissão 3) escolhe quantas peças saem.
      drops: mockDrops((window as unknown as { __mockDrops?: number }).__mockDrops ?? 3),
      teams: { attackers: mockGame.teams.attackers.map((p, i) => ({ ...p, mvp: i === 0 })), defenders: mockGame.teams.defenders },
    })
  }, 28000)
}

// Pré-visualização: TAB mostra a tabela durante a partida simulada.
window.addEventListener('keydown', e => { if (e.key === 'Tab' && mockGame && !(mockGame.tournament && mockGame.economy.canBuy)) { e.preventDefault(); emitNui('game:scoreboard', true) } })
// B abre o menu de compra (no FiveM é o client que abre; a NUI fecha-o com B/Esc via game:buyClose).
let mockBuy = false
window.addEventListener('keydown', e => {
  if (e.key.toLowerCase() !== 'b' || !mockGame?.economy.canBuy || mockBuy) return
  mockBuy = true
  setTimeout(() => emitNui('game:buy', true))
})
export const mockBuyClosed = () => { mockBuy = false; emitNui('game:buy', false) }
window.addEventListener('keyup', e => { if (e.key === 'Tab') emitNui('game:scoreboard', false) })
// 1 / 2 trocam a arma na mão (no FiveM é o client que envia game:slot).
window.addEventListener('keydown', e => {
  if (!mockGame || mockGame.phase !== 'live') return
  if (e.key === '1' && mockGame.economy.primary) emitNui('game:slot', 'primary')
  if (e.key === '2') emitNui('game:slot', 'pistol')
})

let mockMatch: Match
let mockAccept: Match | null = null
const MOCK_RARITY = [['Common', 'Comum', '#b9bec7'], ['Uncommon', 'Incomum', '#58d878'], ['Rare', 'Rara', '#5b9dff'], ['Epic', 'Épica', '#bd7bff'], ['Legendary', 'Lendária', '#ffb938']]
const MOCK_PIECES: [string, string][] = [['torso_1:12', 'Casaco 12'], ['helmet_1:10', 'Chapéu 10'], ['pants_1:20', 'Calças 20'], ['shoes_1:8', 'Sapatos 8'], ['mask_1:30', 'Máscara 30'], ['tshirt_1:15', 'T-shirt 15'], ['chain_1:5', 'Fio 5'], ['glasses_1:3', 'Óculos 3'], ['torso_1:40', 'Casaco 40'], ['helmet_1:25', 'Chapéu 25']]
function mockDrops(n: number) {
  return Array.from({ length: n }, (_, i) => {
    const [key, name] = MOCK_PIECES[i === 1 && n === 3 ? 0 : i % MOCK_PIECES.length] // com 3, a primeira repete (×2)
    const [rarity, label, color] = MOCK_RARITY[i % MOCK_RARITY.length]
    return { id: `cloth:m:${key}`, name, rarity, label, color, count: 1 }
  })
}
let mockAcceptEnd = 0
/** Envia o estado da aceitação; com todos a aceitar passa ao sorteio e depois ao veto. */
function mockAcceptPush() {
  if (!mockAccept) return
  const left = Math.max(0, (mockAcceptEnd - Date.now()) / 1000)
  if (mockAccept.meAccepted && mockAccept.accepted === mockAccept.total) {
    mockAccept = null
    emitNui('match:update', mockMatch)
    setTimeout(() => {
      mockMatch = { ...mockMatch, phase: 'veto', timeLeft: 20 }
      emitNui('match:update', mockMatch)
    }, 4000)
    return
  }
  emitNui('match:update', { ...mockAccept, timeLeft: left })
}

export function loadMock() {
  data = {
    // Barra de topo: ?nav=classica mostra a barra antiga (no jogo: Config.Lobby.NavStyle).
    navStyle: new URLSearchParams(window.location.search).get('nav') === 'classica' ? 'classica' : 'nova',
    wardrobe: [
      // Igual a Config.Wardrobe (shared/config.lua).
      { id: 'base', label: 'Base', camera: 'body', fields: [
        { key: 'sex', label: 'Sexo', kind: 'range', names: ['Masculino', 'Feminino'] },
        { key: 'dad', label: 'Pai', kind: 'range' }, { key: 'mom', label: 'Mãe', kind: 'range' },
        { key: 'face_md_weight', label: 'Semelhança', kind: 'range', step: 10 },
        { key: 'skin_md_weight', label: 'Tom de pele', kind: 'range', step: 10 },
        { key: 'eye_color', label: 'Olhos', kind: 'range' },
      ] },
      { id: 'face', label: 'Cara', camera: 'face', fields: ([
        ['nose_1', 'Largura do nariz'], ['nose_2', 'Altura do nariz'], ['nose_3', 'Comprimento do nariz'], ['nose_4', 'Ponte do nariz'], ['nose_5', 'Ponta do nariz'], ['nose_6', 'Desvio do nariz'],
        ['eyebrows_5', 'Altura das sobrancelhas'], ['eyebrows_6', 'Profundidade das sobrancelhas'], ['eye_squint', 'Abertura dos olhos'],
        ['cheeks_1', 'Altura das maçãs do rosto'], ['cheeks_2', 'Largura das maçãs do rosto'], ['cheeks_3', 'Bochechas'], ['lip_thickness', 'Lábios'],
        ['jaw_1', 'Largura do maxilar'], ['jaw_2', 'Forma do maxilar'], ['chin_1', 'Altura do queixo'], ['chin_2', 'Comprimento do queixo'], ['chin_3', 'Largura do queixo'], ['chin_4', 'Covinha do queixo'], ['neck_thickness', 'Pescoço'],
      ] as const).map(([key, label]) => ({ key, label, kind: 'range' as const })) },
      { id: 'hair', label: 'Cabelo', camera: 'face', fields: [
        { key: 'hair_1', label: 'Cabelo', kind: 'drawable', texture: 'hair_2' }, { key: 'hair_2', label: 'Variante', kind: 'texture' },
        { key: 'hair_color_1', label: 'Cor', kind: 'hairColor' }, { key: 'hair_color_2', label: 'Madeixas', kind: 'hairColor' },
        { key: 'eyebrows_1', label: 'Sobrancelhas', kind: 'overlay' }, { key: 'eyebrows_3', label: 'Cor das sobrancelhas', kind: 'hairColor' },
        { key: 'beard_1', label: 'Barba', kind: 'overlay' }, { key: 'beard_2', label: 'Densidade da barba', kind: 'range' }, { key: 'beard_3', label: 'Cor da barba', kind: 'hairColor' },
      ] },
      { id: 'clothes', label: 'Roupa', camera: 'body', fields: [
        { key: 'torso_1', label: 'Casaco', kind: 'drawable', texture: 'torso_2' }, { key: 'torso_2', label: 'Cor do casaco', kind: 'texture' }, { key: 'tshirt_2', label: 'Cor da t-shirt', kind: 'texture', hidden: true },
        ...([['tshirt_1', 'T-shirt'], ['arms', 'Braços'], ['pants_1', 'Calças'], ['shoes_1', 'Sapatos'], ['chain_1', 'Colar']] as const)
          .map(([key, label]) => ({ key, label, kind: 'drawable' as const, hidden: key === 'tshirt_1' || key === 'arms' })),
        { key: 'gloves', label: 'Luvas', kind: 'gloves', camera: 'wrist' },
      ] },
      { id: 'props', label: 'Acessórios', camera: 'face', fields: [{ key: 'helmet_1', label: 'Chapéu', kind: 'prop', texture: 'helmet_2' }, { key: 'glasses_1', label: 'Óculos', kind: 'prop', texture: 'glasses_2' }, { key: 'mask_1', label: 'Máscara', kind: 'drawable', texture: 'mask_2' }] },
    ],
    weapons: [
      { id: 'pistol50', label: 'Pistola .50' }, { id: 'combatpdw', label: 'Combat PDW' }, { id: 'assaultsmg', label: 'Assault SMG' },
      { id: 'specialcarbine', label: 'Carabina Especial' }, { id: 'specialcarbine_mk2', label: 'Carabina Especial MK2' },
      { id: 'bullpuprifle', label: 'Bullpup Rifle' }, { id: 'bullpuprifle_mk2', label: 'Bullpup Rifle MK2' },
    ],
    settings: { killSound: true, killSoundId: 'perfect', language: 'pt', weather: 'EXTRASUNNY', hour: 12, friendRequests: true, boostFps: false, hitmarker: true, killName: true, radioVolume: 60, radioClicks: true },
    hours: [{ id: 6, label: 'Amanhecer' }, { id: 9, label: 'Manhã' }, { id: 12, label: 'Meio-dia' }, { id: 16, label: 'Tarde' }, { id: 19, label: 'Pôr do sol' }, { id: 22, label: 'Noite' }, { id: 2, label: 'Madrugada' }],
    weathers: [{ id: 'EXTRASUNNY', label: 'Sol' }, { id: 'CLEAR', label: 'Limpo' }, { id: 'CLOUDS', label: 'Nublado' }, { id: 'RAIN', label: 'Chuva' }, { id: 'FOGGY', label: 'Nevoeiro' }],
    languages: [{ id: 'pt', label: 'Português' }, { id: 'en', label: 'English' }],
    coinPackages: [{ id: 'c500', coins: 500, price: '4,99 €', url: 'https://example.com' }, { id: 'c1100', coins: 1000, bonus: 100, price: '9,99 €', url: 'https://example.com' }, { id: 'c2400', coins: 2000, bonus: 400, price: '19,99 €', url: 'https://example.com', tag: 'Popular' }],
    keyBinds: [['buy', 'Menu de compra', 'B'], ['primary', 'Arma principal', '1'], ['pistol', 'Arma secundária', '2'], ['knife', 'Faca', '3'],
      ['adrenaline', 'Adrenalina', '4'], ['vest', 'Colete', '5'], ['medkit', 'Medkit', '6'], ['scoreboard', 'Tabela da partida', 'TAB'],
      ['radio', 'Falar na rádio', 'LEFTALT']].map(([id, label, d]) => ({ id, label, default: d })),
    keyOptions: Object.fromEntries(['1', '2', '3', '4', '5', '6', '7', '8', '9', 'B', 'G', 'H', 'K', 'L', 'Y', 'U', 'X', 'Z', 'M', 'Q', 'E', 'C', 'F', 'TAB', 'CAPS', 'LEFTALT', 'LEFTCTRL'].map(k => [k, 0])),    reportReasons: [{ id: 'cheating', label: 'Batota' }, { id: 'toxic', label: 'Comportamento tóxico' }, { id: 'griefing', label: 'Antijogo / sabotagem' }, { id: 'name', label: 'Nome ofensivo' }, { id: 'other', label: 'Outro' }],
    // No jogo vem de shared/lang.lua; aqui só alguns exemplos.
    lang: { en: { Ouro: 'Gold', Prata: 'Silver', Platina: 'Platinum', Perfeito: 'Perfect', 'Duelo direto. Sem equipa, sem desculpas — só a tua mira.': 'Straight duel. No team, no excuses — just your aim.' } },
    selfId: 1,
    admin: true,
    profile: {
      id: 1,
      name: 'Jogador #1',
      needsName: !PREVIEW_SKIP_NAME, // pré-visualizações do Ranking (?resultado, ?aba=ranking) saltam o nome
      coins: 2450,
      mmr: 420,
      rank: rankOf(420),
      stats: { wins: 48, losses: 31, kills: 812, deaths: 604, assists: 210, matches: 79, bestStreak: 7, peakMmr: 465, winRate: 60.8, kd: 1.34 },
    },
    party: {
      id: 1,
      leader: 1,
      maxSize: 5,
      members: [
        { id: 1, pid: 1, name: 'Tomás', avatar: 'https://cdn.discordapp.com/embed/avatars/0.png', status: 'available', isLeader: true, rank: rank('gold', 'Ouro', '#e6b84a', 1340, 2, 0.4) },
        { id: 12, pid: 2, name: 'Rafa', status: 'available', isLeader: false, voice: true, rank: rank('platinum', 'Platina', '#46c1c4', 1720, 1, 0.2) },
        { id: 15, pid: 9, name: 'Inês', status: 'available', isLeader: false, rank: rank('silver', 'Prata', '#b4bec8', 1010, 3, 0.7) },
      ],
    },
    modes: [
      { id: '1v1', label: '1v1', teamSize: 1, description: 'Duelo direto. Sem equipa, sem desculpas — só a tua mira.' },
      { id: '2v2', label: '2v2', teamSize: 2, description: 'Dupla contra dupla. Comunicação e trocas rápidas decidem cada ronda.' },
      { id: '5v5', label: '5v5', teamSize: 5, description: 'Atacantes contra defensores, escolha e banimento de mapas, primeira equipa a 4 rondas vence.' },
    ],
    ranks: MOCK_RANKS,
  }

  const members = data.party.members.map(m => ({ id: m.id, name: m.name, avatar: m.avatar, rank: m.rank }))
  mockMatch = {
    id: 1, mode: '5v5', phase: 'draw', myTeam: 'attackers', turn: 'attackers', firstBan: 'attackers', timeLeft: 4, deadline: 0,
    maps: [
      { id: 'docks', label: 'Porto', color: '#2f6f9f', description: 'Contentores e gruas no porto de Los Santos. Linhas longas e flancos apertados.' },
      { id: 'refinery', label: 'Refinaria', color: '#b5652b', description: 'Tubagens, tanques e passadiços em vários níveis.' },
      { id: 'quarry', label: 'Pedreira', color: '#8a7356', description: 'Terreno irregular com cobertura natural e terraços.' },
      { id: 'post', label: 'Post OP', color: '#7a5a2f', description: 'Telhados e armazéns dos correios.' },
      { id: 'farm', label: 'Quinta', color: '#4f7a3a', description: 'Celeiros, campos abertos e silos.' },
    ],
    votesPerPlayer: 2,
    teams: {
      attackers: [...members, { id: 4, name: 'Kaze', rank: members[0].rank }, { id: 20, name: 'Leo', rank: members[2].rank }],
      defenders: ['Nyx', 'Vortex', 'Duarte', 'Sara', 'Miguel'].map((name, i) => ({ id: 30 + i, name, rank: members[i % 3].rank })),
    },
  }

  document.body.classList.add('browser-preview')
  emitNui('lobby:open', data)
  emitNui('lobby:nameplates', [{ id: 1, x: 0.5, y: 0.3 }, { id: 12, x: 0.4, y: 0.33 }, { id: 15, x: 0.6, y: 0.33 }])
  if (!PREVIEW_SKIP_NAME) setTimeout(() => emitNui('party:invited', { partyId: 99, from: { id: 4, pid: 18, name: 'Kaze' }, expiresIn: 60 }), 1200)
}

// Pré-visualização: K simula a minha morte e mostra o relatório de combate (no jogo vem do servidor).
window.addEventListener('keydown', e => {
  if (e.key !== 'k' || !mockGame) return
  const r = rankOf(1480)
  emitNui('game:spectate', { name: 'Kaze' })
  emitNui('game:combat', {
    killedBy: { name: 'Nyx', mmr: 1480, rank: r, weapon: 'specialcarbine' },
    dealt: 187, taken: 100, kills: 1,
    rows: [
      { name: 'Nyx', dealt: 64, taken: 100, iKilled: false, killedMe: true, weapon: 'specialcarbine' },
      { name: 'Vortex', dealt: 100, taken: 0, iKilled: true, killedMe: false, weapon: 'advancedrifle' },
      { name: 'Duarte', dealt: 23, taken: 0, iKilled: false, killedMe: false, weapon: 'pistol50' },
    ],
  })
})

/** Gestor de mapas (/pvpmapas) no browser: window.postMessage({ action: 'maps:open' }) abre com estes dados. */
export const MOCK_MAPS = {
  offered: 3,
  modes: [{ id: '1v1', label: '1v1' }, { id: '2v2', label: '2v2' }, { id: '5v5', label: '5v5' }],
  maps: [
    {
      id: 'vespucci', label: 'Vespucci', custom: false, hidden: false, enabled: true,
      modes: { '1v1': true, '2v2': true, '5v5': true }, veto: { '1v1': true, '2v2': true, '5v5': true },
      radius: { '1v1': { value: 100, own: false }, '2v2': { value: 180, own: false }, '5v5': { value: 360, own: true } },
      center: { x: -1180.4, y: -1510.2, z: 4.4 },
      spawns: { a: { x: -1320.1, y: -1630.8, z: 4.1, w: 40 }, b: { x: -1040.6, y: -1390.3, z: 5.0, w: 220 } },
      cars: { a: [{ x: -1315.2, y: -1622.4, z: 4.2, w: 40 }], b: [] },
      fixed: [{ x: -1045.1, y: -1385.0, z: 5.0, w: 220, name: 'sultan' }],
      defense: 'none', attack: 'cars', avoid: [{ x: -1400, y: -1700, r: 160 }], photo: false,
    },
    {
      id: 'praia', label: 'Praia', custom: true, hidden: false, enabled: true,
      modes: { '1v1': true, '2v2': true, '5v5': true }, veto: { '1v1': false, '2v2': false, '5v5': false }, reason: 'faltam os spawns a e b',
      radius: { '1v1': { value: 100, own: false }, '2v2': { value: 180, own: false }, '5v5': { value: 325, own: false } },
      center: { x: -1600.2, y: -1050.7, z: 13.0 }, spawns: {},
      cars: { a: [], b: [] }, fixed: [], defense: 'cars', attack: 'none', avoid: [], photo: false,
    },
    {
      id: 'sandy', label: 'Sandy Shores', custom: false, hidden: true, enabled: true,
      modes: { '1v1': true, '2v2': true, '5v5': true }, veto: { '1v1': false, '2v2': false, '5v5': false }, reason: 'apagado',
      radius: { '1v1': { value: 100, own: false }, '2v2': { value: 180, own: false }, '5v5': { value: 325, own: false } },
      center: { x: 1850, y: 3700, z: 33 }, spawns: { a: { x: 1700, y: 3600, z: 34, w: 0 }, b: { x: 2000, y: 3800, z: 33, w: 180 } },
      cars: { a: [], b: [] }, fixed: [], defense: 'cars', attack: 'cars', avoid: [], photo: false,
    },
  ],
}

/**
 * Torneio de exemplo (aba Torneio). No browser: ?torneio=vazio | inscricoes | podio (sem nada: bracket com a 1.ª ronda jogada).
 * 8 equipas, a minha é a "Os Brabos" (seed 3).
 */
function mockTournament() {
  const mode = new URLSearchParams(window.location.search).get('torneio') || 'bracket'
  if (mode === 'vazio') return { ok: true, tournament: false }
  const names: [string, string, string, number?][] = [
    ['Clutch Kings', 'Nyx', 'Vortex', 14], ['Headhunters', 'Kaze', 'Sara', 22], ['Os Brabos', 'Duarte', 'Miguel', 1], ['Last Round', 'Rafa', 'Inês', 31],
    ['Flick Masters', 'Leo', 'Bruno', 45], ['Zona Norte', 'Marta', 'Zé', 52], ['Sem Plano', 'Hugo', 'Rita', 63], ['Night Owls', 'Tiago', 'Joana'],
  ]
  const teams = names.map(([name, p1, p2, pid], i) => ({
    id: i + 1, name, seed: mode === 'inscricoes' ? undefined : i + 1, self: i === 2,
    players: [{ name: p1, pid, linked: !!pid }, { name: p2, pid: pid ? pid + 1 : undefined, linked: !!pid }],
  }))
  const date = { year: 2026, month: 12, day: 21, hour: 18, min: 0, wday: 1, startsIn: 2 * 86400 + 3600 * 3 }
  const prizes = [{ place: 1, text: '50€' }, { place: 2, text: 'VIP ACCESS ALL para os dois jogadores' }, { place: 3, text: '1.500 Coins para cada jogador' }]
  // Fila "Torneio" (aba Jogar): ?fila=antes (antes da hora) | espera (à espera do adversário, por omissão) | falta (fora da fila)
  const fila = new URLSearchParams(window.location.search).get('fila') || 'espera'
  const queue = fila === 'antes'
    ? { startsIn: 3600 * 5 + 1234, bracket: true, registered: true, status: 'playing' }
    : { startsIn: 0, bracket: true, registered: true, status: 'playing', match: 6, rival: 'Headhunters', rivalReady: fila === 'falta', deadlineIn: 9 * 60 + 12 }
  const base = { id: 1, name: 'Clutch PvP · Torneio Oficial 2v2', format: '2v2', date, prizes, teams, mine: 3, eliminated: false, queue }
  if (mode === 'inscricoes') return { ok: true, tournament: { ...base, state: 'inscricoes', rounds: [], third: false, podium: false, next: false } }
  // Seeds 1v8, 4v5, 2v7, 3v6 (como o servidor).
  type M = { id: number; round: number; position: number; a?: number; b?: number; winner?: number; scoreA?: number; scoreB?: number; state: string; third: boolean }
  const m = (id: number, round: number, position: number, a?: number, b?: number, winner?: number, sa?: number, sb?: number, state = 'pendente', third = false): M =>
    ({ id, round, position, a, b, winner, scoreA: sa, scoreB: sb, state, third })
  // ?torneio=grande: 24 equipas (bracket de 32 com 8 byes), 1.ª ronda a meio, um jogo ao vivo.
  if (mode === 'grande') {
    const names24 = ['Clutch Kings', 'Headhunters', 'Os Brabos', 'Last Round', 'Flick Masters', 'Zona Norte', 'Sem Plano', 'Night Owls',
      'Equipa Vortex', 'Raiders', 'Lobos', 'Fénix', 'Os Tugas', 'Tiro Certo', 'Bala Perdida', 'Sniper Bros', 'Faca na Liga', 'Porto Boys',
      'Lisboa Squad', 'Os Fantasmas', 'Dupla Fatal', 'Kings 2', 'Mira Laser', 'Os Calmos']
    const teams24 = names24.map((name, i) => ({ id: i + 1, name, seed: i + 1, self: i === 2, players: [{ name: `J${i * 2 + 1}`, linked: true }, { name: `J${i * 2 + 2}`, linked: true }] }))
    let order = [1, 2]
    while (order.length < 32) { const n: number[] = []; for (const s of order) { n.push(s, order.length * 2 + 1 - s) } order = n }
    let id = 0
    const r1 = Array.from({ length: 16 }, (_, p) => {
      const a = order[p * 2], b = order[p * 2 + 1]
      id++
      if (b > 24) return m(id, 1, p + 1, a, undefined, a, undefined, undefined, 'bye')
      if (p % 3 === 0) return m(id, 1, p + 1, a, b, a, 6, 2, 'terminado')
      if (p === 5) return m(id, 1, p + 1, a, b, undefined, undefined, undefined, 'a_jogar')
      return m(id, 1, p + 1, a, b, undefined, undefined, undefined, 'pronto')
    })
    const later = (round: number, count: number) => Array.from({ length: count }, (_, p) => m(++id, round, p + 1))
    const rounds = [r1, later(2, 8), later(3, 4), later(4, 2), later(5, 1)]
    const labels = ['Ronda 1', 'Oitavos de final', 'Quartos de final', 'Meias-finais', 'Final']
    const liveId = r1[5].id
    return { ok: true, tournament: { ...base, teams: teams24, mine: 3, state: 'a_decorrer', rounds: rounds.map((ms, i) => ({ round: i + 1, label: labels[i], matches: ms })),
      third: m(++id, 5, 1, undefined, undefined, undefined, undefined, undefined, 'pendente', true), podium: false, next: false, canWatch: new URLSearchParams(window.location.search).get('caster') === '1',
      live: { id: liveId, a: r1[5].a ? names24[r1[5].a - 1] : '?', b: r1[5].b ? names24[r1[5].b - 1] : '?', playing: true, scoreA: 3, scoreB: 2, round: 6 },
      lives: [{ id: liveId, a: r1[5].a ? names24[r1[5].a - 1] : '?', b: r1[5].b ? names24[r1[5].b - 1] : '?', playing: true, scoreA: 3, scoreB: 2, round: 6 }] } }
  }
  if (mode === 'podio') {
    const r1 = [m(1, 1, 1, 1, 8, 1, 13, 4, 'terminado'), m(2, 1, 2, 4, 5, 4, 13, 11, 'terminado'), m(3, 1, 3, 2, 7, 2, 13, 6, 'terminado'), m(4, 1, 4, 3, 6, 3, 13, 9, 'terminado')]
    const r2 = [m(5, 2, 1, 1, 4, 1, 13, 10, 'terminado'), m(6, 2, 2, 2, 3, 3, 9, 13, 'terminado')]
    const r3 = [m(7, 3, 1, 1, 3, 3, 11, 13, 'terminado')]
    const third = m(8, 3, 1, 4, 2, 2, 7, 13, 'terminado', true)
    return { ok: true, tournament: { ...base, state: 'terminado', rounds: [
      { round: 1, label: 'Quartos de final', matches: r1 }, { round: 2, label: 'Meias-finais', matches: r2 }, { round: 3, label: 'Final', matches: r3 },
    ], third, podium: { first: 3, second: 1, third: 2 }, next: false } }
  }
  const r1 = [m(1, 1, 1, 1, 8, 1, 13, 4, 'terminado'), { ...m(2, 1, 2, 4, 5, 5, undefined, undefined, 'terminado'), dq: 'a' }, m(3, 1, 3, 2, 7, 2, 13, 6, 'terminado'), m(4, 1, 4, 3, 6, 3, 13, 9, 'terminado')]
  const r2 = [m(5, 2, 1, 1, 5, undefined, undefined, undefined, 'a_jogar'), m(6, 2, 2, 2, 3, undefined, undefined, undefined, 'pronto')]
  const r3 = [m(7, 3, 1)]
  return { ok: true, tournament: { ...base, state: 'a_decorrer', rounds: [
    { round: 1, label: 'Quartos de final', matches: r1 }, { round: 2, label: 'Meias-finais', matches: r2 }, { round: 3, label: 'Final', matches: r3 },
  ], third: m(8, 3, 1, undefined, undefined, undefined, undefined, undefined, 'pendente', true), podium: false, next: r2[1],
  live: { id: 5, a: 'Clutch Kings', b: 'Flick Masters', playing: true, scoreA: 4, scoreB: 3, round: 8 },
  lives: [{ id: 5, a: 'Clutch Kings', b: 'Flick Masters', playing: true, scoreA: 4, scoreB: 3, round: 8 }], canWatch: true, canStats: true } }
}

/** Caster a assistir a P5 (botão "Assistir" na aba Torneio, ou ?espectar=1 / ?espectar=livre no browser). */
function mockSpectate() {
  const free = new URLSearchParams(window.location.search).get('espectar') === 'livre'
  const pl = (id: number, name: string, alive: boolean, kills: number, deaths: number) => ({ id, name, alive, kills, deaths })
  emitNui('lobby:close', {})
  emitNui('admin:spectate', {
    state: {
      round: 9, phase: 'live', score: { attackers: 5, defenders: 3 }, tournament: true,
      rules: { regulation: 10, half: 5, toWin: 6, overtime: false, otRound: false, pistol: false, matchpoint: { attackers: true, defenders: false } },
      labels: { attackers: 'Clutch Kings', defenders: 'Flick Masters' },
      teams: { attackers: [pl(1, 'Nyx', true, 9, 4), pl(2, 'Vortex', false, 6, 7)], defenders: [pl(3, 'Leo', true, 7, 6), pl(4, 'Bruno', true, 5, 8)] },
    },
    target: free ? undefined : 'Nyx', targetSide: free ? false : 'attackers', free, keys: true,
  })
  if (!free) emitNui('admin:spectateHud', { hp: 86, armour: 42, clip: 23, reserve: 90, weapon: 'specialcarbine' })
  // Kill feed e "Zona a fechar" para quem assiste (no jogo vêm de pvp:admin:spectateKill e da zona desenhada no client).
  setTimeout(() => {
    emitNui('game:kill', { killer: 'Nyx', killerSide: 'attackers', victim: 'Bruno', victimSide: 'defenders', weapon: 'Carabina Especial', headshot: true, mine: false })
    emitNui('game:kill', { killer: 'Leo', killerSide: 'defenders', victim: 'Vortex', victimSide: 'attackers', weapon: 'Pistola .50', mine: false })
    emitNui('game:stormClosing', true)
  }, 800)
}
if (new URLSearchParams(window.location.search).get('espectar')) setTimeout(mockSpectate, 1500)

/** Caster a ver o banimento de mapas (?veto=caster): o veto só a ver, com o nome das equipas do torneio. */
if (new URLSearchParams(window.location.search).get('veto') === 'caster') setTimeout(() => {
  const r = rank('gold', 'Ouro', '#e6b84a', 1372, 2, 0.55)
  const p = (id: number, name: string) => ({ id, name, rank: r })
  const maps = ['porto', 'pedreira', 'praia', 'sandy', 'docas'].map((id, i) => ({ id, label: ['Porto', 'Pedreira', 'Praia', 'Sandy Shores', 'Docas'][i],
    description: '', color: ['#2b6cb0', '#9c4221', '#2c7a7b', '#b7791f', '#4a5568'][i], bannedBy: i === 1 ? 'attackers' : i === 3 ? 'attackers' : undefined }))
  emitNui('match:update', { id: 9, mode: '2v2', phase: 'veto', watching: true, labels: { attackers: 'Clutch Kings', defenders: 'Flick Masters' },
    turn: 'defenders', firstBan: 'attackers', votesPerPlayer: 2, turns: 2, turnsDone: 1, bansThisTurn: 2, timeLeft: 14, maps,
    teams: { attackers: [p(1, 'Nyx'), p(2, 'Vortex')], defenders: [p(3, 'Leo'), p(4, 'Bruno')] } })
}, 1500)

/** Partida do torneio (pré-visualização): ?jogo=torneio&ronda=10&pontos=5-4&fase=buy|live&menu=0
 *  Ronda 1 ou 6 = só .50 (sem menu); nas outras o menu de armas abre sozinho (TAB/Esc fecha; B/TAB volta a abrir). */
function mockTournamentGame() {
  const q = new URLSearchParams(window.location.search)
  const round = Number(q.get('ronda') || 2)
  const [a, d] = (q.get('pontos') || '1-0').split('-').map(Number)
  const phase = (q.get('fase') || 'buy') as 'buy' | 'live'
  const reg = 10, half = 5
  const ot = round > reg, k = round - reg
  // ?seguida=attackers|defenders: quem ganhou a ronda anterior do prolongamento (fica em MATCHPOINT).
  const streak = q.get('seguida')
  const mp = {
    attackers: ot ? streak === 'attackers' : a + 1 >= 6,
    defenders: ot ? streak === 'defenders' : d + 1 >= 6,
  }
  const pistol = round === 1 || round === half + 1
  const player = (id: number, name: string, kills: number) => ({ id, name, avatar: id % 2 ? 'https://cdn.discordapp.com/embed/avatars/' + (id % 6) + '.png' : undefined, alive: true, kills, deaths: 2, assists: 1, money: 0 })
  mockGame = {
    mode: '2v2', map: 'Pedreira', round, roundsToWin: 6, phase, timeLeft: phase === 'buy' ? 60 : 140, deadline: 0,
    swapped: round === half + 1 && phase === 'buy',
    score: { attackers: a, defenders: d }, myTeam: 'attackers', myId: 1,
    tournament: { regulation: reg, half, toWin: 6, overtime: ot, otRound: ot ? k : false, pistol, matchpoint: mp },
    teams: { attackers: [player(1, 'Tomás', 9), player(12, 'Rafa', 6)], defenders: [player(30, 'Nyx', 7), player(31, 'Vortex', 5)] },
    economy: {
      money: 0, nextMin: 0, pistol: 'pistol50', primary: pistol ? undefined : 'advancedrifle', choice: 'advancedrifle',
      canBuy: phase === 'buy' && !pistol, sellable: { primary: false, pistol: false },
      catalog: ([['specialcarbine', 'Carabina Especial'], ['bullpuprifle', 'Bullpup Rifle'], ['specialcarbine_mk2', 'Carabina Especial MK2'],
        ['bullpuprifle_mk2', 'Bullpup Rifle MK2'], ['advancedrifle', 'Espingarda Avançada']] as const)
        .map(([id, label]) => ({ id, label, category: 'primary' as const, price: 0 })),
    },
    items: [
      { id: 'adrenaline', label: 'Adrenalina', key: '4', count: 2, price: 0, max: 2, sellable: 0 },
      { id: 'vest', label: 'Colete', key: '5', count: 1, price: 0, max: 1, sellable: 0, infinite: true },
      { id: 'medkit', label: 'Medkit', key: '6', count: 1, price: 0, max: 1, sellable: 0, infinite: true },
    ],
  }
  emitNui('lobby:close', {})
  emitNui('game:state', mockGame)
  emitNui('game:vitals', { hp: 100, armour: 100, clip: pistol ? 9 : 30, reserve: 90 })
  emitNui('game:slot', pistol ? 'pistol' : 'primary')
  if (mockGame.economy.canBuy && q.get('menu') !== '0') { mockBuy = true; setTimeout(() => emitNui('game:buy', true), 300) }
}
if (new URLSearchParams(window.location.search).get('jogo') === 'torneio') setTimeout(mockTournamentGame, 1200)
// Torneio: TAB também abre o menu de armas na preparação (no FiveM é o client que o abre).
window.addEventListener('keydown', e => {
  if (e.key !== 'Tab' || e.repeat || !mockGame?.tournament || !mockGame.economy.canBuy || mockBuy) return
  mockBuy = true
  setTimeout(() => emitNui('game:buy', true))
})
const mockTourLoadout: Record<string, Record<string, string>> = {}
const mockTourSkins: Record<string, string> = {}
// Placar ao vivo (aba Torneio, bracket a meio): a cada 5 s a P5 ganha uma ronda, como o evento tournament:live do jogo.
if (!new URLSearchParams(window.location.search).get('torneio')) {
  let a = 4, b = 3, round = 8
  setInterval(() => {
    if (a >= 6 || b >= 6) return
    round += 1
    if (round % 2) a += 1; else b += 1
    emitNui('tournament:live', { id: 5, a: 'Clutch Kings', b: 'Flick Masters', playing: true, scoreA: a, scoreB: b, round })
  }, 5000)
}
// Pré-visualização do menu de compra: ?jogo=compra&dinheiro=3100 (partida simulada com o menu B já aberto).
if (new URLSearchParams(window.location.search).get('jogo') === 'compra') setTimeout(() => {
  startMockGame()
  const money = Number(new URLSearchParams(window.location.search).get('dinheiro') || 3100)
  mockGame = { ...mockGame, timeLeft: 600, economy: { ...mockGame.economy, money } }
  emitNui('game:state', mockGame)
  mockBuy = true
  setTimeout(() => emitNui('game:buy', true), 300)
}, 1200)

// Pré-visualização do TAB: ?jogo=tab (5v5 a meio da ronda, com mortos, um que saiu e ranks variados; a tabela fica aberta).
// &lado=defenders põe-te nos defensores; &tabtorneio=1 mostra a versão do torneio (sem dinheiro).
if (new URLSearchParams(window.location.search).get('jogo') === 'tab') setTimeout(() => {
  const q = new URLSearchParams(window.location.search)
  const ranks = [rank('bronze', 'Bronze', '#c98a5a', 420, 2, .4), rank('silver', 'Prata', '#c4ced8', 820, 3, .7), rank('gold', 'Ouro', '#e6b84a', 1372, 2, .55),
    rank('platinum', 'Platina', '#5fd4c4', 1720, 1, .2), rank('diamond', 'Diamante', '#7ab8ff', 2140, 1, .3), rank('master', 'Mestre', '#ff6b8a', 2900, 1, 1)]
  const pl = (id: number, name: string, k: number, d: number, a: number, alive: boolean, money: number, r: number, left = false) =>
    ({ id, name, avatar: id % 2 ? 'https://cdn.discordapp.com/embed/avatars/' + (id % 6) + '.png' : undefined, alive, left, kills: k, deaths: d, assists: a, money, rank: ranks[r] })
  startMockGame()
  const mine = (q.get('lado') === 'defenders' ? 'defenders' : 'attackers') as 'attackers' | 'defenders'
  const atk = [pl(1, 'Tomás', 14, 6, 3, true, 4350, 2), pl(12, 'Rafa_Clutch', 11, 8, 5, false, 1200, 3), pl(15, 'Inês', 9, 9, 7, true, 2850, 1),
    pl(4, 'Kaze', 6, 10, 2, true, 3900, 0), pl(20, 'xX_Leonardo_Xx', 4, 11, 4, false, 650, 4)]
  const def = [pl(30, 'Nyx', 13, 7, 2, true, 3400, 5), pl(31, 'Vortex', 10, 9, 6, false, 2100, 2), pl(32, 'Duarte', 8, 10, 3, true, 4100, 3),
    pl(33, 'Sara', 7, 11, 8, true, 1900, 1), pl(34, 'Miguel', 2, 6, 1, false, 0, 0, true)]
  const tour = q.get('tabtorneio') === '1'
  mockGame = {
    ...mockGame, phase: 'live', timeLeft: 600, round: 15, score: { attackers: 8, defenders: 6 }, myTeam: mine, myId: mine === 'attackers' ? 1 : 32,
    teams: { attackers: atk, defenders: def }, economy: { ...mockGame.economy, canBuy: false },
    ...(tour ? { mode: '5v5', roundsToWin: 6, round: 9, score: { attackers: 4, defenders: 4 },
      tournament: { regulation: 10, half: 5, toWin: 6, overtime: false, otRound: false, pistol: false, matchpoint: { attackers: false, defenders: false } } } : {}),
  }
  emitNui('game:state', mockGame)
  emitNui('game:vitals', { hp: 74, armour: 50, clip: 23, reserve: 90 })
  emitNui('game:slot', 'pistol')
  setTimeout(() => emitNui('game:scoreboard', true), 300)
}, 1200)

// Pré-visualização do ecrã final: ?resultado=vitoria (sobe de Prata III para Ouro I) ou ?resultado=derrota
// (desce de Platina I para Ouro III); &t=ms congela a animação da barra do rank nesse instante.
const mockResultKind = new URLSearchParams(window.location.search).get('resultado')
if (mockResultKind) {
  const wait = setInterval(() => { // espera pelo lobby simulado (loadMock) para o App já estar a ouvir
    if (!data) return
    clearInterval(wait)
    const win = mockResultKind !== 'derrota'
    // Mesma conta que o servidor (Game.MmrBreakdown + Ranks.Performance): vitória 135 → 175 (Bronze → Prata), derrota 610 → 599 (Platina → Ouro).
    const before = rankOf(win ? 135 : 610)
    const after = rankOf(win ? 175 : 599)
    const players = ['Tomás', 'Rafa', 'Inês', 'Kaze', 'Leo'].map((name, i) => ({ id: i === 0 ? 1 : 40 + i, name, alive: true, kills: 7 - i, deaths: 3 + i % 2, assists: i, money: 0, mvp: win && i === 0 }))
    const enemies = ['Nyx', 'Vortex', 'Duarte', 'Sara', 'Miguel'].map((name, i) => ({ id: 60 + i, name, alive: true, kills: 5 - i, deaths: 4, assists: 1, money: 0, mvp: !win && i === 0 }))
    emitNui('game:result', {
      won: win, winner: win ? 'attackers' : 'defenders', myTeam: 'attackers', score: win ? { attackers: 13, defenders: 9 } : { attackers: 8, defenders: 13 },
      map: 'Pedreira', mode: '5v5', mmrBefore: before.mmr, mmrAfter: after.mmr, rankBefore: before, rank: after,
      mmrLines: win
        ? [{ label: 'Vitória', value: 28 }, { label: 'Abates ({0})', arg: 7, value: 7 }, { label: 'Assistências ({0})', arg: 2, value: 1 }, { label: 'Headshots ({0})', arg: 4, value: 1 }, { label: 'Dano ({0})', arg: 1284, value: 2 }, { label: 'MVP da partida', value: 4 }, { label: 'Acima da média da equipa', value: 3 }, { label: 'Limite do bónus ({0})', arg: 12, value: -6 }]
        : [{ label: 'Derrota', value: -20 }, { label: 'Abates ({0})', arg: 4, value: 4 }, { label: 'Assistências ({0})', arg: 3, value: 1 }, { label: 'Dano ({0})', arg: 702, value: 1 }, { label: 'Acima da média da equipa', value: 3 }],
      stats: win ? { kills: 7, deaths: 3, assists: 2, headshots: 4, damage: 1284, mvp: true } : { kills: 4, deaths: 6, assists: 3, headshots: 1, damage: 702, mvp: false },
      xp: win ? 250 : 100,
      drops: win ? mockDrops(2) : undefined,
      teams: { attackers: players, defenders: enemies },
    })
  }, 150)
}

// ?aba=ranking (ou passe, loja, ...): abre essa aba (clica no separador da barra de topo).
const MOCK_TAB = new URLSearchParams(window.location.search).get('aba')
if (MOCK_TAB) {
  const wait = setInterval(() => {
    const tab = [...document.querySelectorAll('button')].find(b => (b.getAttribute('aria-label') || b.textContent || '').trim().toLowerCase() === MOCK_TAB)
    if (!tab) return
    clearInterval(wait)
    tab.click()
  }, 150)
}
