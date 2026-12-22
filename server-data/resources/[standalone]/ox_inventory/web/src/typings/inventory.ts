import { Slot } from './slot';

export enum InventoryType {
  PLAYER = 'player',
  SHOP = 'shop',
  CONTAINER = 'container',
  CRAFTING = 'crafting',
}

export type CraftXp = {
  skill: string;
  level: number;
  xp: number;
  /** XP total em que o nível atual começou */
  current: number;
  /** XP total do próximo nível (undefined = nível máximo) */
  next?: number;
  /** XP pessoal por skill (todas as usadas nas receitas da bancada) */
  skills?: Record<string, CraftXp>;
  /** XP do job atual do jogador, por skill */
  job?: { name: string; label?: string; skills: Record<string, CraftXp> };
  /** influência do jogador (job) nos territórios usados pelas receitas */
  territories?: Record<string, { influence: number; label?: string }>;
};

export type MenuOption = {
  label: string;
  description?: string;
  icon?: string;
  disabled?: boolean;
  /** só para ler: não se carrega, mas não fica apagada */
  readOnly?: boolean;
};

export type GarageVehicle = {
  id: string;
  plate: string;
  model?: string | number;
  label: string;
  alias: string;
  favorite: boolean;
  inGarage: boolean;
  /** 0-100 */
  body: number;
  engine: number;
  fuel: number;
};

export type BankTransaction = {
  kind: 'deposit' | 'withdraw' | 'purchase' | 'transfer_in' | 'transfer_out';
  amount: number;
  note: string;
  other: string;
  /** unix (segundos) */
  time: number;
};

export type BankAccount = {
  id: string;
  type: 'personal' | 'society' | 'friend';
  label: string;
  balance: number;
  history: BankTransaction[];
};

export type BankState = {
  accounts: BankAccount[];
  shared: { identifier: string; name: string; pid?: number }[];
  cash: number;
  currency: string;
  maxShared: number;
  name: string;
  /** ID fixo da conta */
  pid?: number;
};

export type BankResult = { ok: boolean; message?: string; state?: BankState };

/** Uma arma à venda, com o que tem montado. */
export type MarketListing = {
  id: number;
  name: string;
  label: string;
  price: number;
  seller: string;
  sold: boolean;
  durability?: number;
  /** nomes dos acessórios */
  components: string[];
};

export type MarketState = {
  listings: MarketListing[];
  mine: MarketListing[];
  /** dinheiro das vendas por recolher */
  earnings: number;
  bank: number;
  cash: number;
  maxListings: number;
  maxPrice: number;
};

export type MarketResult = { ok: boolean; message?: string; state?: MarketState };

export type Inventory = {
  id: string;
  type: string;
  slots: number;
  gridW?: number;
  gridH?: number;
  items: Slot[];
  maxWeight?: number;
  label?: string;
  groups?: Record<string, number>;
  /** crafting: progresso de XP do jogador */
  xp?: CraftXp;
  index?: number;
  /** type 'menu': opções (botões) do menu */
  menu?: MenuOption[];
  /** type 'menu': mostra só o menu, encostado à direita, com o jogo à vista */
  clear?: boolean;
  /** type 'garage': veículos do jogador */
  garage?: { vehicles: GarageVehicle[]; isPound: boolean };
  /** type 'bank': contas e movimentos do jogador */
  bank?: BankState;
  /** type 'market': anúncios e ganhos */
  market?: MarketState;
};
