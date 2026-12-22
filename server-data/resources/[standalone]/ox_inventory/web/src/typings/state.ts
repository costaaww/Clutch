import { Inventory } from './inventory';
import { Slot } from './slot';

export type GridSettings = {
  enabled: boolean;
  allowRotation: boolean;
  /** false = o peso não conta (limites por stack): a interface esconde-o */
  weightEnabled: boolean;
  /** true = balas guardadas na arma (carregadores); esconde 'remover munição' */
  ammoEnabled: boolean;
  contextMenu: boolean;
  tooltip: boolean;
  weaponPanel: boolean;
  autoSort: boolean;
  autoSortRotation: boolean;
  metadata: { maxLabel: number; maxDescription: number };
};

export type ClothingPiece = { id: string; label: string; state: 0 | 1 | 2 };

export type HotbarRef = { name: string; serial?: string; slot?: number };

export type State = {
  leftInventory: Inventory;
  rightInventory: Inventory;
  /** atalhos 1-5: referências a itens (o item não sai do inventário) */
  hotbar: (HotbarRef | false)[];
  /** peças de roupa: 2 = vestida, 1 = tirada (repõe), 0 = nada para repor */
  clothing: ClothingPiece[];
  itemAmount: number;
  shiftPressed: boolean;
  isBusy: boolean;
  /** item em arrasto e rotação pretendida (tecla R) */
  drag: { inventory: string; slot: number; name: string; rot: number } | null;
  /** item sob o cursor (para rodar com R fora de drag & drop) */
  hover: { inventory: string; slot: number } | null;
  grid: GridSettings;
  additionalMetadata: Array<{ metadata: string; value: string }>;
  history?: {
    leftInventory: Inventory;
    rightInventory: Inventory;
  };
};

export type TerritoryGroup = {
  key: string;
  label: string;
  color: string;
  count: number;
  min: number;
  owner: boolean;
};

export type TerritoryStatus = 'empty' | 'idle' | 'tie' | 'min' | 'gaining' | 'losing' | 'holding';

export type TerritoryData = {
  id: string;
  label: string;
  owner?: string;
  ownerLabel?: string;
  color: string;
  /** 0-100 */
  influence: number;
  status: TerritoryStatus;
  dominant?: string;
  dominantLabel?: string;
  dominantColor?: string;
  /** grupo do jogador nesta zona */
  you?: string;
  groups: TerritoryGroup[];
};
