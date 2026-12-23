export type Tab = 'play' | 'loadout' | 'pass' | 'wardrobe' | 'inventory' | 'shop' | 'settings' | 'ranking' | 'tournament' | 'admin'

export type PlayerStatus = 'available' | 'searching' | 'in_match'

export interface Rank {
  id: string
  name: string
  color: string
  mmr: number
  min: number
  max?: number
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
  /** Câmara própria deste campo (ex.: relógio → pulso); senão usa a da secção. */
  camera?: string
  /** Não aparece no editor (ex.: t-shirt, que vem do casaco). */
  hidden?: boolean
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
  /** O modo tem partidas alternativas (ex.: 5v4 quando falta gente). */
  alt?: boolean
}

/** Pedido para completar uma partida de outra fila (só o líder recebe). */
export interface FillRequest {
  mode: string
  label: string
  from: string
  missing: number
  expiresIn: number
  /** Calculado na NUI ao receber. */
  expiresAt: number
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
  /** Na vez da minha equipa: ids dos colegas que votaram para banir este mapa. */
  votes?: number[]
}

export interface Match {
  id: number
  mode: string
  phase: 'accept' | 'draw' | 'veto' | 'ready'
  /** Fase accept: jogadores que já aceitaram, total, se eu aceitei e os segundos para aceitar. */
  accepted?: number
  total?: number
  meAccepted?: boolean
  acceptTime?: number
  /** Partida alternativa (equipas desiguais): formato, jogadores da minha equipa e da outra, se o meu grupo é separado. */
  alt?: { format: string; mine: number; theirs: number; split?: boolean }
  myTeam: Side
  /** Caster/staff a ver (sem equipa, não vota). */
  watching?: boolean
  /** Torneio: nome de cada equipa (só para quem vê). */
  labels?: Partial<Record<Side, string>>
  turn?: Side
  firstBan: Side
  /** Votos de cada jogador por ronda (os mais votados da equipa são banidos). */
  votesPerPlayer?: number
  /** Rondas de banimento (uma por equipa), rondas já feitas e quantos mapas a ronda atual bane. */
  turns?: number
  turnsDone?: number
  bansThisTurn?: number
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
  /** Rank do jogador (pelo MMR atual); mostrado no TAB. */
  rank?: Rank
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
  /** Torneio: arma principal escolhida (fica para as rondas seguintes). */
  choice?: string
}

/** Partida do torneio (shared/tournament_rules.lua, TR.Info): ronda, prolongamento e matchpoint. */
export interface TournamentRules {
  regulation: number
  half: number
  toWin: number
  overtime: boolean
  /** Ronda dentro do prolongamento (1, 2...); false em tempo regulamentar. */
  otRound: number | false
  /** Ronda só com Pistola .50. */
  pistol: boolean
  /** Lados que ganham a partida se vencerem esta ronda. */
  matchpoint: Record<Side, boolean>
}

export interface GameState {
  mode: string
  map: string
  round: number
  roundsToWin: number
  /** Primeira preparação depois da troca de lados. */
  swapped?: boolean
  /** Só nas partidas do torneio. */
  tournament?: TournamentRules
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
  /** Torneio: usar não gasta (colete e medkit). */
  infinite?: boolean
}

export interface KillFeed {
  key: number
  killer?: string
  killerSide?: Side
  victim: string
  victimSide: Side
  weapon?: string
  /** id da arma (shared/weapons.lua), para o ícone. */
  weaponId?: string
  headshot?: boolean
  /** Fui eu que matei ou morri. */
  mine?: boolean
}

/** Peça recebida no fim da partida (sorteada no servidor). */
/** Relatório de combate da ronda (só o meu). killedBy: quem me matou, ou a causa (tempestade/suicídio). */
export interface CombatReport {
  killedBy?: { name?: string; avatar?: string; mmr?: number; rank?: Rank; weapon?: string; cause?: 'storm' | 'suicide' }
  dealt: number
  taken: number
  kills: number
  rows: { name: string; avatar?: string; dealt: number; taken: number; iKilled: boolean; killedMe: boolean; weapon?: string }[]
  roundEnd?: boolean
}

export interface MatchDrop { id: string; name: string; rarity: string; label: string; color: string; count: number }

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
  /** Rank antes da partida (a barra do ecrã final anima de rankBefore para rank). */
  rankBefore?: Rank
  teams: Record<Side, GamePlayer[]>
  drops?: MatchDrop[]
  /** Linhas do MMR aplicado (label é texto da NUI, arg entra no {0}). */
  mmrLines?: { label: string; value: number; arg?: number }[]
  stats?: { kills: number; deaths: number; assists: number; headshots: number; damage: number; mvp: boolean }
  /** XP do passe ganho nesta partida. */
  xp?: number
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
  killSound: boolean
  killSoundId: string
  language: string
  /** Clima das partidas (id de Config.Settings.Weathers). */
  weather: string
  /** Hora do dia nas partidas (id de Config.Settings.Hours). */
  hour: number
  /** Aceita pedidos de amizade. */
  friendRequests: boolean
  boostFps: boolean
  /** Números de dano a flutuar onde acertas (vermelho: vida, azul: colete). */
  hitmarker?: boolean
  /** "KILLED nome" por baixo da mira ao matar (todos os modos). */
  killName?: boolean
  /** Rádio (pma-voice): volume 0-100 e bips ao falar. */
  radioVolume?: number
  radioClicks?: boolean
  keys?: Record<string, string>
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
  /** Não o tem, mas o VIP dele dá acesso (pode usá-lo enquanto o VIP durar). */
  vip?: boolean
}

/** VIPs da Loja (Shop.Vip): subscrições em Coins. Datas em segundos unix (do servidor). */
export interface VipTier { id: string; label: string; price: number; clothes: boolean; weapons: boolean; best: boolean; ends?: number }
export interface VipData { tiers: VipTier[]; days: number; maxDays: number; now: number; clothes?: number; weapons?: number }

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
  /** Sem valor: o pacote fica até a staff agendar outro. */
  bundleEndsIn?: number
  vip?: VipData
  /** Caixa de roupa à venda: preço e probabilidade (weight) de cada raridade. */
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
  /** Barra de topo do lobby (Config.Lobby.NavStyle): 'nova' (por defeito) ou 'classica'. */
  navStyle?: 'nova' | 'classica'
  /** Segundos de espera até ao matchmaking inteligente (antes disso: FFA). */
  smartAfter?: number
  coinPackages?: CoinPackage[]
  keyBinds?: import('./binds').KeyBindDef[]
  keyOptions?: Record<string, number>
  weapons: WeaponInfo[]
  wardrobe: WardrobeSection[]
  settings: Settings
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
  /** Staff (moderador ou admin): aba Admin só com a Moderação. */
  staff?: boolean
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

/** Pacote de Coins à venda na Tebex (Config.CoinPackages). */
export interface CoinPackage {
  id: string
  coins: number
  bonus?: number
  price: string
  url: string
  tag?: string
}

export interface ClothingRarity {
  id: string
  label: string
  color: string
  price: number
  /** Probabilidade relativa numa caixa. */
  weight?: number
}

/** Vestuário: peças que o jogador tem (ids 'cloth:<m|f>:<campo>:<n>') e campos que são roupa. */
export interface ClothingData extends Result {
  /** VIP de roupa ativo até (unix): pode vestir todas as peças permitidas. */
  vip?: number
  /** Sexo da personagem guardada ('m' | 'f'). */
  sex?: string
  /** Pacotes de roupa (Config.Clothing.Packs) com o preço já ajustado pelo servidor. */
  packs?: { id: string; label: string; price: number; fullPrice: number; items: string[]; owned: boolean }[]
  owned: string[]
  /** Loja diária de roupa deste jogador (ids) e segundos até renovar. */
  daily?: string[]
  dailyEndsIn?: number
  /** only = lista fechada de peças (todas grátis). */
  slots: { key: string; free?: boolean; prop?: boolean; only?: number[]; extraFree?: number[] }[]
  rarities: ClothingRarity[]
  /** Raridade de peças acima de Comum: { [id]: rarityId }. */
  rarity: Record<string, string>
  /** Lista fechada por sexo: { m: { torso_1: [0, 1, 4, ...] } }. */
  list?: Record<string, Record<string, number[]>>
  /** Nomes do GTA: { m: { torso_1: { '15': 'Nome' } } }. */
  names?: Record<string, Record<string, Record<string, string>>>
  /** Roupa inicial grátis por sexo: { m: { torso_1: 38 } }. */
  defaults?: Record<string, Record<string, number>>
  /** Nomes à mão por id ('cloth:m:torso_1:15'), têm prioridade. */
  customNames?: Record<string, string>
}

export interface PassReward {
  coins?: number
  crate?: boolean
  crateId?: string
  item?: string
  label?: string
  weapon?: string
  /** Arma e modelo da skin (para a ver em 3D, como na Loja). */
  weaponId?: string
  model?: string
  icon?: string
  color?: string
  rarity?: string
  /** Som de kill (id em Config.Settings.KillSounds). */
  sound?: string
  /** Peça de roupa (a versão do sexo do jogador); slot = nome do campo (Casaco, Calças...). */
  clothing?: boolean
  slot?: string
  /** Peça de roupa do sexo do jogador, para a vestir no boneco (pré-visualização). */
  preview?: string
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
  /** Recompensa já resgatada (o servidor só paga quando o jogador carrega em Resgatar). */
  claimed?: boolean
  xp: number
  /** Desafio extra do passe premium; locked = o jogador não tem o premium. */
  premium?: boolean
  locked?: boolean
  /** Dá também uma caixa: o nome dela. */
  crate?: string
  crateId?: string
}

export interface PassData extends Result {
  /** O que o premium dá além das recompensas: desafios extra e % de XP a mais nas armas. */
  perks?: { daily: number; weekly: number; weaponXp: number }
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

/** Dados do Vestuário vindos do Lua: listas vazias chegam como {} (ou em falta) e passam a []. */
export function normalizeClothing(res: Result): ClothingData {
  const d = res as ClothingData
  const arr = <T,>(v: T[] | undefined): T[] => (Array.isArray(v) ? v : [])
  return {
    ...d,
    owned: arr(d.owned),
    daily: arr(d.daily),
    packs: arr(d.packs),
    slots: arr(d.slots),
    rarities: arr(d.rarities),
    rarity: d.rarity && typeof d.rarity === 'object' ? d.rarity : {},
  }
}

// ------------------------------------------------------------------ torneio (server/tournament.lua, aba Torneio)

export interface TournamentPlayer {
  name: string
  pid?: number
  avatar?: string
  /** false: ainda não entrou no servidor com este Discord (o nome é o do Discord). */
  linked: boolean
}

export interface TournamentTeam {
  id: number
  name: string
  seed?: number
  players: TournamentPlayer[]
  /** A equipa de quem está a ver. */
  self: boolean
}

export type TournamentMatchState = 'pendente' | 'pronto' | 'a_jogar' | 'terminado' | 'bye'

export interface TournamentMatch {
  id: number
  round: number
  position: number
  a?: number
  b?: number
  winner?: number
  scoreA?: number
  scoreB?: number
  state: TournamentMatchState
  third: boolean
  /** Desclassificação por falta: 'a', 'b' ou 'ab' (as duas). */
  dq?: 'a' | 'b' | 'ab'
}

/** Fila "Torneio" (aba Jogar) do ponto de vista de quem pede (Tournament.QueueView). */
export interface TournamentQueue {
  /** Segundos até ao início (0 = já começou). */
  startsIn: number | false
  /** O bracket já foi gerado. */
  bracket: boolean
  /** Quem pede está inscrito numa equipa. */
  registered: boolean
  status?: 'playing' | 'waiting' | 'out' | 'none'
  match?: number
  rival?: string
  rivalReady?: boolean
  playing?: boolean
  /** Segundos até à desclassificação por falta (só com a partida pronta e o torneio a decorrer). */
  deadlineIn?: number
}

export interface TournamentRound {
  round: number
  label: string
  matches: TournamentMatch[]
}

export interface TournamentDate {
  year: number
  month: number
  day: number
  hour: number
  min: number
  /** 0 = domingo. */
  wday: number
  /** Segundos até começar (negativo se já passou). */
  startsIn: number
}

export interface TournamentInfo {
  id: number
  name: string
  format: string
  state: 'inscricoes' | 'a_decorrer' | 'terminado'
  date: TournamentDate | false
  prizes: { place: number; text: string }[]
  teams: TournamentTeam[]
  rounds: TournamentRound[]
  third: TournamentMatch | false
  podium: { first?: number; second?: number; third?: number } | false
  mine: number | false
  next: TournamentMatch | false
  eliminated: boolean
  /** Partida do torneio a decorrer no servidor (só há uma de cada vez). playing: já começou (dá para assistir). */
  live?: TournamentLive | false
  /** Todas as partidas a decorrer (várias ao mesmo tempo). */
  lives?: TournamentLive[]
  queue?: TournamentQueue | false
  /** Staff: vê a sub-aba Estatísticas (o callback dos dados volta a confirmar no servidor). */
  canStats?: boolean
  /** Caster do torneio ou staff: mostra o botão "Assistir". */
  canWatch?: boolean
}

/** Partida do torneio ao vivo. Placar (rondas ganhas de a e b), ronda e prolongamento chegam a cada ronda
 *  (evento tournament:live); ausentes antes da 1.ª ronda começar. */
export interface TournamentLive {
  id: number
  a: string
  b: string
  playing: boolean
  scoreA?: number
  scoreB?: number
  round?: number
  overtime?: boolean
  otRound?: number | false
}

export interface TournamentData extends Result {
  tournament: TournamentInfo | false
}
