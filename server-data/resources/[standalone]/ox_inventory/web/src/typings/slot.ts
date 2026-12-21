export type Slot = {
  slot: number;
  name?: string;
  count?: number;
  weight?: number;
  metadata?: {
    [key: string]: any;
  };
  durability?: number;
  /** 0 = orientação original, 1 = rodado 90° (largura e altura trocadas) */
  rot?: number;
};

export type SlotWithItem = Slot & {
  name: string;
  count: number;
  weight: number;
  durability?: number;
  price?: number;
  currency?: string;
  ingredients?: { [key: string]: number };
  duration?: number;
  /** crafting: nível mínimo, XP ganho, nº de unidades produzidas */
  level?: number;
  xp?: number;
  /** crafting: skill do XP pessoal; nível/XP do job; skill do job */
  skill?: string;
  jobLevel?: number;
  jobXp?: number;
  jobSkill?: string;
  /** crafting: influência territorial (acesso mínimo e escalões de custo/tempo) */
  influence?:
    | string
    | {
        zone: string;
        access?: number;
        min?: number;
        tiers?: { from?: number; ingredients?: { [key: string]: number }; duration?: number }[];
      };
  image?: string;
  grade?: number | number[];
};
