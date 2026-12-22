import { isSlotWithItem } from '../helpers';
import { evaluateDrop } from '../helpers/grid';
import { store } from '../store';
import { DragSource, DropTarget } from '../typings';
import { Items } from '../store/items';
import { buyItem } from '../thunks/buyItem';

export const onBuy = (source: DragSource, target: DropTarget) => {
  const { inventory: state } = store.getState();

  const sourceInventory = state.rightInventory;
  const targetInventory = state.leftInventory;

  const sourceSlot = sourceInventory.items[source.item.slot - 1];

  if (!isSlotWithItem(sourceSlot)) throw new Error(`Item ${sourceSlot.slot} name === undefined`);

  if (sourceSlot.count === 0) return;

  const sourceData = Items[sourceSlot.name];

  if (sourceData === undefined) return console.error(`Item ${sourceSlot.name} data undefined!`);

  const count =
    state.itemAmount !== 0
      ? sourceSlot.count
        ? state.itemAmount > sourceSlot.count
          ? sourceSlot.count
          : state.itemAmount
        : state.itemAmount
      : 1;

  // O destino na grelha do jogador tem de ter espaço para o item (ou ser um stack compatível).
  const evaluation = evaluateDrop({
    state,
    sourceType: source.inventory,
    sourceSlot: source.item.slot,
    targetType: target.inventory,
    hoveredSlot: target.item.slot,
    rot: target.rot ?? 0,
    grab: target.grab ?? source.grab,
    startRot: source.startRot,
    count,
  });

  if (!evaluation.ok || evaluation.mode === 'swap') return;

  const targetSlot = targetInventory.items[evaluation.slot - 1];

  if (targetSlot === undefined) return console.error(`Target slot undefined`);

  store.dispatch(
    buyItem({
      fromSlot: sourceSlot.slot,
      fromType: sourceInventory.type,
      toSlot: targetSlot.slot,
      toType: targetInventory.type,
      count: count,
      rot: evaluation.rot,
    })
  );
};
