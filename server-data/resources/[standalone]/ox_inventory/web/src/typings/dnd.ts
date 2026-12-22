import { Inventory } from './inventory';
import { Slot, SlotWithItem } from './slot';

export type DragSource = {
  item: Pick<SlotWithItem, 'slot' | 'name'>;
  inventory: Inventory['type'];
  image?: string;
  /** célula do item (0-based, relativa ao canto superior esquerdo) onde o jogador pegou */
  grab?: { x: number; y: number };
  /** rotação do item quando o arrasto começou */
  startRot?: number;
};

export type DropTarget = {
  item: Pick<Slot, 'slot'>;
  inventory: Inventory['type'];
  /** rotação absoluta pretendida no destino */
  rot?: number;
  grab?: { x: number; y: number };
};
