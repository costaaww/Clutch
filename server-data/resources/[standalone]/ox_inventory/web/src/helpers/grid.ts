import { isEqual } from 'lodash-es';
import { Items } from '../store/items';
import { HotbarRef, Inventory, InventoryType, Slot, SlotWithItem, State } from '../typings';
import { getTargetInventory, isSlotWithItem } from './index';

/** Shops e crafting são catálogos: mostram-se em lista (1 célula por entrada, sem tamanhos). */
export const LIST_COLUMNS = 5;

export const isListInventory = (inv: Pick<Inventory, 'type'>) =>
  inv.type === InventoryType.SHOP || inv.type === InventoryType.CRAFTING;

export const getGridWidth = (inv: Pick<Inventory, 'type' | 'gridW'>) =>
  // listas (lojas) seguem a largura da grelha do jogador quando o cliente a envia; senão LIST_COLUMNS
  Math.max(1, inv.gridW || LIST_COLUMNS);

export const getGridHeight = (inv: Pick<Inventory, 'type' | 'gridW' | 'slots'>) =>
  Math.ceil(inv.slots / getGridWidth(inv));

/** Linhas à vista em todos os painéis: as do inventário do jogador, no máximo 5 (acima disso faz scroll). */
export const getVisibleRows = (left: Pick<Inventory, 'type' | 'gridW' | 'slots'>) => Math.min(5, getGridHeight(left));

/** Quantos se levam ao arrastar: metade com Shift, a quantidade escrita, ou tudo. */
export const getDragCount = (state: Pick<State, 'shiftPressed' | 'itemAmount'>, item: SlotWithItem) =>
  state.shiftPressed && item.count > 1
    ? Math.floor(item.count / 2)
    : state.itemAmount === 0 || state.itemAmount > item.count
      ? item.count
      : state.itemAmount;

/** Tamanho [largura, altura] de um item para uma rotação (0 | 1). */
export const getItemSize = (name: string | undefined, rot = 0): [number, number] => {
  const size = name ? Items[name]?.size : undefined;
  const w = size?.[0] ?? 1;
  const h = size?.[1] ?? 1;

  return rot === 1 ? [h, w] : [w, h];
};

export const cellOf = (slot: number, gridW: number) => ({
  x: (slot - 1) % gridW,
  y: Math.floor((slot - 1) / gridW),
});

export const slotAt = (x: number, y: number, gridW: number) => y * gridW + x + 1;

/** Mapa célula (slot) -> slot âncora do item que a ocupa. `ignore` = âncoras a ignorar. */
export const buildOccupancy = (inv: Inventory, ignore: number[] = []) => {
  const gridW = getGridWidth(inv);
  const gridH = getGridHeight(inv);
  const occ = new Map<number, number>();
  const list = isListInventory(inv);

  for (const slot of inv.items) {
    if (!isSlotWithItem(slot) || ignore.includes(slot.slot)) continue;

    const [w, h] = list ? [1, 1] : getItemSize(slot.name, slot.rot ?? 0);
    const { x, y } = cellOf(slot.slot, gridW);

    for (let dy = 0; dy < h; dy++) {
      for (let dx = 0; dx < w; dx++) {
        if (x + dx < gridW && y + dy < gridH) occ.set(slotAt(x + dx, y + dy, gridW), slot.slot);
      }
    }
  }

  return occ;
};

const rectFits = (occ: Map<number, number>, gridW: number, gridH: number, x: number, y: number, w: number, h: number) => {
  if (x < 0 || y < 0 || x + w > gridW || y + h > gridH) return false;

  for (let dy = 0; dy < h; dy++) {
    for (let dx = 0; dx < w; dx++) {
      if (occ.has(slotAt(x + dx, y + dy, gridW))) return false;
    }
  }

  return true;
};

const reserveRect = (occ: Map<number, number>, gridW: number, x: number, y: number, w: number, h: number, owner: number) => {
  for (let dy = 0; dy < h; dy++) {
    for (let dx = 0; dx < w; dx++) occ.set(slotAt(x + dx, y + dy, gridW), owner);
  }
};

/** Primeiro espaço livre (linha a linha) para um item; tenta rodado se permitido. */
export const findSpot = (
  inv: Inventory,
  name: string,
  opts: { rot?: number; allowRotate?: boolean; ignore?: number[] } = {}
): { slot: number; rot: number } | undefined => {
  const gridW = getGridWidth(inv);
  const gridH = getGridHeight(inv);
  const occ = buildOccupancy(inv, opts.ignore);
  const rots = [opts.rot ?? 0];

  if (opts.allowRotate && Items[name]?.canRotate) rots.push(rots[0] === 0 ? 1 : 0);

  for (const rot of rots) {
    const [w, h] = getItemSize(name, rot);

    for (let y = 0; y + h <= gridH; y++) {
      for (let x = 0; x + w <= gridW; x++) {
        if (rectFits(occ, gridW, gridH, x, y, w, h)) return { slot: slotAt(x, y, gridW), rot };
      }
    }
  }
};

export type Rect = { x: number; y: number; w: number; h: number };

export type DropEvaluation = {
  ok: boolean;
  mode: 'move' | 'swap' | 'stack';
  /** slot a enviar ao servidor (âncora) */
  slot: number;
  rot: number;
  /** retângulo a realçar no inventário de destino (0-based) */
  rect?: Rect;
};

const canStackSlots = (source: Slot, target: Slot) =>
  source.name === target.name && isEqual(source.metadata, target.metadata);

/**
 * Avalia um drop. Espelha as regras do servidor (que continua a ser a autoridade):
 * - célula ocupada por outro item -> stack (se possível) ou troca (cada item tem de caber no lugar do outro);
 * - célula livre -> mover o item (com o seu tamanho/rotação) com a âncora dada pelo ponto onde foi agarrado.
 */
export const evaluateDrop = (params: {
  state: State;
  sourceType: string;
  sourceSlot: number;
  targetType: string;
  hoveredSlot: number;
  rot: number;
  grab?: { x: number; y: number };
  startRot?: number;
  count: number;
}): DropEvaluation => {
  const { state, sourceType, sourceSlot, targetType, hoveredSlot, count } = params;
  const { sourceInventory, targetInventory } = getTargetInventory(state, sourceType, targetType);
  const source = sourceInventory.items[sourceSlot - 1];
  const invalid: DropEvaluation = { ok: false, mode: 'move', slot: hoveredSlot, rot: 0 };

  if (!isSlotWithItem(source)) return invalid;

  const data = Items[source.name];
  const rot = data?.canRotate ? params.rot : 0;
  const sameInventory = sourceType === InventoryType.PLAYER === (targetType === InventoryType.PLAYER);
  const fromList = isListInventory(sourceInventory);
  const gridW = getGridWidth(targetInventory);
  const gridH = getGridHeight(targetInventory);
  const hovered = cellOf(hoveredSlot, gridW);

  const occHover = buildOccupancy(targetInventory, sameInventory ? [sourceSlot] : []);
  const coverSlot = occHover.get(hoveredSlot);

  if (coverSlot !== undefined) {
    const target = targetInventory.items[coverSlot - 1];

    if (!isSlotWithItem(target)) return invalid;

    const [tw, th] = getItemSize(target.name, target.rot ?? 0);
    const targetPos = cellOf(coverSlot, gridW);
    const rect: Rect = { x: targetPos.x, y: targetPos.y, w: tw, h: th };

    if (data?.stack && canStackSlots(source, target)) {
      // stack cheio (limite por slot): o servidor recusa; só se junta o que couber
      const full = data.limit !== undefined && (target.count ?? 0) >= data.limit;

      return { ok: !full, mode: 'stack', slot: coverSlot, rot, rect };
    }

    // trocas não existem a partir de lojas/crafting
    if (fromList) return { ...invalid, slot: coverSlot, rect };

    const [sw, sh] = getItemSize(source.name, rot);
    const sourcePos = cellOf(sourceSlot, getGridWidth(sourceInventory));
    const sourceGridW = getGridWidth(sourceInventory);
    const sourceGridH = getGridHeight(sourceInventory);

    // 1) origem -> posição do alvo
    const ignoreTarget = sameInventory ? [coverSlot, sourceSlot] : [coverSlot];
    const occTarget = buildOccupancy(targetInventory, ignoreTarget);
    let ok = rectFits(occTarget, gridW, gridH, targetPos.x, targetPos.y, sw, sh);

    // 2) alvo -> posição da origem
    if (ok) {
      let occSource: Map<number, number>;

      if (sameInventory) {
        occSource = occTarget;
        reserveRect(occSource, gridW, targetPos.x, targetPos.y, sw, sh, sourceSlot);
      } else {
        occSource = buildOccupancy(sourceInventory, [sourceSlot]);
      }

      ok = rectFits(occSource, sourceGridW, sourceGridH, sourcePos.x, sourcePos.y, tw, th);
    }

    return { ok, mode: 'swap', slot: coverSlot, rot, rect };
  }

  // célula livre: mover. A âncora depende do ponto onde o item foi agarrado.
  const [w, h] = getItemSize(source.name, rot);
  let grab = params.grab ?? { x: 0, y: 0 };

  if (params.startRot !== undefined && params.startRot !== rot) grab = { x: grab.y, y: grab.x };

  const gx = Math.min(Math.max(grab.x, 0), w - 1);
  const gy = Math.min(Math.max(grab.y, 0), h - 1);
  const ax = hovered.x - gx;
  const ay = hovered.y - gy;
  const rect: Rect = { x: ax, y: ay, w, h };

  const fullMove = count >= (source.count ?? 1);
  const occMove = buildOccupancy(targetInventory, sameInventory && fullMove ? [sourceSlot] : []);
  const inBounds = ax >= 0 && ay >= 0 && ax + w <= gridW && ay + h <= gridH;
  const ok = inBounds && rectFits(occMove, gridW, gridH, ax, ay, w, h);

  return { ok, mode: 'move', slot: inBounds ? slotAt(ax, ay, gridW) : hoveredSlot, rot, rect };
};

/** Pode o item rodar no sítio? (cabe com a rotação oposta, ignorando-se a si próprio) */
export const canRotateInPlace = (inv: Inventory, slot: number) => {
  const item = inv.items[slot - 1];

  if (!isSlotWithItem(item) || !Items[item.name]?.canRotate || isListInventory(inv)) return undefined;

  const rot = item.rot === 1 ? 0 : 1;
  const gridW = getGridWidth(inv);
  const gridH = getGridHeight(inv);
  const [w, h] = getItemSize(item.name, rot);
  const { x, y } = cellOf(slot, gridW);

  return rectFits(buildOccupancy(inv, [slot]), gridW, gridH, x, y, w, h) ? rot : undefined;
};

export type { SlotWithItem };

export const HOTBAR_SLOTS = 5;

/** Procura no inventário o slot de um atalho: o stack que lá foi posto, senão outro igual. 0 = não encontrado. */
export const findHotbarSlot = (inv: Pick<Inventory, 'items'>, ref: HotbarRef | false | undefined): number => {
  if (!ref) return 0;

  const matches = (item: Slot | undefined) =>
    !!item && isSlotWithItem(item) && item.name === ref.name && (!ref.serial || item.metadata?.serial === ref.serial);
  const own = ref.slot ? inv.items?.[ref.slot - 1] : undefined;

  return (matches(own) ? own : inv.items?.find(matches))?.slot ?? 0;
};

/** Slots do inventário ligados a cada atalho (índice 0 = tecla 1). 0 = atalho vazio ou item em falta. */
export const getHotbarSlots = (inv: Pick<Inventory, 'items'>, refs: (HotbarRef | false)[]): number[] =>
  Array.from({ length: HOTBAR_SLOTS }, (_, i) => findHotbarSlot(inv, refs[i]));
