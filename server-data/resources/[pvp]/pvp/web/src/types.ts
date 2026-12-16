export type Tab = 'play' | 'loadout' | 'pass' | 'wardrobe' | 'shop' | 'settings' | 'ranking' | 'admin'

export type PlayerStatus = 'available' | 'searching' | 'in_match'

export interface Rank {
  id: string
  name: string
  color: string
  mmr: number
  min: number
  max?: number
  division?: number
  divisionLabel: string
  progress: number
  toNext?: number
}

export interface RankDef {
  id: string
  name: string
  color: string
  min: number
  max?: number
}

export interface Profile {
  /** ID permanente (ordem de chegada ao servidor). */
  id: number
  name: string
  /** Ainda não escolheu o nome (primeira entrada). */
  needsName?: boolean
  coins: number
  mmr: number
  rank: Rank
  stats: {
    wins: number
    losses: number
    kills: number
    deaths: number
    assists: number
    matches: number
    bestStreak: number
    peakMmr: number
    winRate: number
    kd: number
  }
}

export interface PartyMember {
  /** Server id (interno, para ações). */
  id: number
  /** ID permanente mostrado ao jogador. */
  pid: number
  name: string
  /** Avatar do Discord (URL do CDN do Discord, validado no servidor). */
  avatar?: string
  status: PlayerStatus
  isLeader: boolean
  /** Está no chat de voz do grupo. */
  voice?: boolean
  rank: Rank
  /** Skin guardada (formato esx_skin). */
  skin?: Skin
}

export type Skin = Record<string, number>

export interface WardrobeField {
  key: string
  label: string
  kind: string
  /** Nomes por valor (ex.: sexo). */
  names?: string[]
  step?: number
  /** Campo de textura que volta a 0 quando este muda. */
  texture?: string
}

export interface WardrobeSection {
  id: string
  label: string
  /** Câmara do editor usada ao abrir a secção. */
  camera?: string
  fields: WardrobeField[]
}

export interface EditCamera {
  id: string
  label: string
}

export interface SkinPreview extends Result {
  skin: Skin
  limits: Record<string, [number, number]>
}

export interface QueueInfo {
  mode: string
  elapsed: number
  /** Calculado na NUI ao receber (Date.now() - elapsed). */
  startedAt: number
}

export interface Party {
  id: number
  leader: number
  maxSize: number
  members: PartyMember[]
  queue?: QueueInfo
}

/** Jogadores à procura por modo. */
export type Counts = Record<string, number>

export type Side = 'attackers' | 'defenders'

export interface MatchMap {
  id: string
  label: string
  description: string
  color: string
  bannedBy?: Side
}

export interface Match {
  id: number
  mode: string
  phase: 'draw' | 'veto' | 'ready'
  myTeam: Side
  turn?: Side
  firstBan: Side
  timeLeft: number
  /** Calculado na NUI ao receber. */
  deadline: number
  maps: MatchMap[]
  map?: string
  teams: Record<Side, { id: number; name: string; avatar?: string; rank: Rank }[]>
}

export interface GamePlayer {
  id: number
  name: string
  /** Avatar do Discord (URL do CDN do Discord, validado no servidor). */
  avatar?: string
  alive?: boolean
  left?: boolean
  kills: number
  deaths: number
  assists: number
  mvp?: boolean
  /** Colegas: dinheiro atual. Adversários: dinheiro no início da ronda. */
  money?: number
}

export type WeaponCategory = 'primary' | 'pistol'

export interface Economy {
  money: number
  /** Dinheiro garantido na próxima ronda (o prémio se a equipa perder). */
  nextMin: number
  /** Armas compradas nesta ronda (podem ser vendidas). */
  sellable: Record<WeaponCategory, boolean>
  primary?: string
  pistol: string
  canBuy: boolean
  catalog: { id: string; label: string; category: WeaponCategory; price: number }[]
}

export interface GameState {
  mode: string
  map: string
  round: number
  roundsToWin: number
  /** Primeira preparação depois da troca de lados. */
  swapped?: boolean
  phase: 'buy' | 'live' | 'end'
  timeLeft: number
  /** Calculado na NUI ao receber. */
  deadline: number
  score: Record<Side, number>
  roundWinner?: Side
  myTeam: Side
  /** Id do próprio jogador (realça a linha no TAB). */
  myId?: number
  /** Prolongamento (ganha quem tiver 2 rondas de vantagem). */
  overtime?: boolean
  teams: Record<Side, GamePlayer[]>
  economy: Economy
  items: GameItem[]
}

/** Vida (0–100), colete e munição da arma na mão (sem arma: sem clip/reserve). Enviado pelo client. */
export interface Vitals {
  hp: number
  armour: number
  clip?: number
  reserve?: number
}

/** Arma na mão durante a partida (tecla 1 / 2). */
export type WeaponSlot = 'primary' | 'pistol' | 'knife'

export interface GameItem {
  id: string
  label: string
  key: string
  count: number
  price: number
  max: number
  /** Quantos foram comprados nesta ronda (podem ser vendidos). */
  sellable: number
}

export interface KillFeed {
  key: number
  killer?: string
  killerSide?: Side
  victim: string
  victimSide: Side
  weapon?: string
  headshot?: boolean
  /** Fui eu que matei ou morri. */
  mine?: boolean
}

export interface GameResult {
  won: boolean
  winner: Side
  myTeam: Side
  score: Record<Side, number>
  map: string
  mode: string
  mmrBefore?: number
  mmrAfter?: number
  rank?: Rank
  teams: Record<Side, GamePlayer[]>
}

export interface LeaderboardEntry {
  position: number
  name: string
  /** Avatar do Discord (URL do CDN do Discord, validado no servidor). */
  avatar?: string
  mmr: number
  wins: number
  losses: number
  rank: Rank
  self?: boolean
}

export interface Leaderboard extends Result {
  top: LeaderboardEntry[]
  me?: LeaderboardEntry
  /** Perfil acabado de ler no servidor (rank e estatísticas atuais). */
  profile: Profile
  season?: SeasonInfo
}

export interface SeasonInfo {
  id: number
  name: string
  /** Segundos até a temporada acabar. */
  endsIn: number
}

export interface Mode {
  id: string
  label: string
  teamSize: number
  description: string
}

export interface Settings {
  hitmarker: boolean
  killSound: boolean
  killSoundId: string
  language: string
  /** Clima das partidas (id de Config.Settings.Weathers). */
  weather: string
  /** Hora do dia nas partidas (id de Config.Settings.Hours). */
  hour: number
  /** Aceita pedidos de amizade. */
  friendRequests: boolean
}

export interface ShopItem {
  id: string
  category: 'weapon_skin'
  weapon: string
  weaponLabel: string
  /** Raridade, modelo (para a pré-visualização) e ícone em web/public/skins/icons. */
  rarity: string
  model: string
  icon: string
  label: string
  color: string
  price: number
  /** Só nas respostas de shop:get: o jogador já tem este item. */
  owned?: boolean
}

export interface ShopBundle {
  id: string
  label: string
  discount: number
  items: ShopItem[]
  /** Preço para este jogador (desconto sobre os itens que ainda não tem); 0 se já tem tudo. */
  price: number
  fullPrice: number
}

export interface ShopData extends Result {
  coins: number
  daily: ShopItem[]
  dailyEndsIn: number
  bundle: ShopBundle
  bundleEndsIn: number
}

export interface WeaponInfo {
  id: string
  label: string
}

/** Uma arma no Loadout: progresso, acessórios por slot e os equipados ({ [slot]: id do acessório }). */
export interface LoadoutWeapon {
  id: string
  label: string
  category: 'pistol' | 'primary' | 'melee'
  xp: number
  level: number
  /** XP do nível atual e do seguinte (to ausente no nível máximo). */
  from: number
  to?: number
  slots: { id: string; label: string; options: { id: string; label: string; level: number }[] }[]
  equipped: Record<string, string>
  /** Estatísticas validadas pelo servidor (todas as partidas). */
  stats?: { kills: number; headshots: number; hits: number }
}

export interface LoadoutData extends Result {
  weapons: LoadoutWeapon[]
  maxLevel: number
}

export interface WardrobeData extends Result {
  /** Todas as skins; `owned` diz se o jogador a tem. */
  skins: ShopItem[]
  /** { [weaponId]: itemId } */
  equipped: Record<string, string>
}

export interface LobbyOpen {
  weapons: WeaponInfo[]
  wardrobe: WardrobeSection[]
  settings: Settings
  killSounds: { id: string; label: string }[]
  weathers: { id: string; label: string }[]
  hours?: { id: number; label: string }[]
  selfId: number
  profile: Profile
  party: Party
  counts?: Counts
  match?: Match
  modes: Mode[]
  ranks: RankDef[]
  languages: { id: string; label: string }[]
  /** Motivos de report (Config.Reports.Reasons). */
  reportReasons?: { id: string; label: string }[]
  /** Só true para admins (mostra a aba Admin; o servidor verifica cada ação). */
  admin?: boolean
  /** Dicionários do Lua (shared/lang.lua) por idioma. */
  lang: Record<string, Record<string, string>>
}

export interface Invite {
  partyId: number
  from: { id: number; pid: number; name: string }
  expiresIn: number
  expiresAt: number
}

export interface OnlinePlayer {
  id: number
  pid: number
  name: string
  status: PlayerStatus
  inParty: boolean
}

export interface Nameplate {
  id: number
  x: number
  y: number
}

export interface Result {
  ok: boolean
  error?: string
  message?: string
}

export interface ChatMessage {
  key: number
  /** Server id de quem escreveu. */
  id: number
  pid: number
  name: string
  text: string
}

export interface ClothingRarity {
  id: string
  label: string
  color: string
  price: number
}

/** Vestuário: peças que o jogador tem (ids 'cloth:<m|f>:<campo>:<n>') e campos que são roupa. */
export interface ClothingData extends Result {
  owned: string[]
  slots: { key: string; free?: boolean; prop?: boolean }[]
  rarities: ClothingRarity[]
  /** Raridade de peças acima de Comum: { [id]: rarityId }. */
  rarity: Record<string, string>
}

export interface PassReward {
  coins?: number
  crate?: boolean
  item?: string
  label?: string
  weapon?: string
  icon?: string
  color?: string
  rarity?: string
}

export interface PassLevel {
  level: number
  free: PassReward
  premium: PassReward
  freeClaimed: boolean
  premiumClaimed: boolean
}

export interface Challenge {
  id: string
  label: string
  goal: number
  progress: number
  completed: boolean
  coins: number
  xp: number
  /** Dá também uma caixa de roupa. */
  crate?: boolean
}

export interface PassData extends Result {
  season: SeasonInfo
  xp: number
  level: number
  xpPerLevel: number
  premium: boolean
  premiumPrice: number
  levels: PassLevel[]
  challenges: { daily: Challenge[]; weekly: Challenge[] }
  dailyEndsIn: number
  weeklyEndsIn: number
}

export interface Friend {
  pid: number
  name: string
  /** Avatar do Discord (URL do CDN do Discord, validado no servidor). */
  avatar?: string
  online: boolean
  status?: PlayerStatus
}

export interface FriendsData extends Result {
  friends: Friend[]
  incoming: Friend[]
  outgoing: Friend[]
  blocked: { pid: number; name: string; avatar?: string }[]
  max: number
}
