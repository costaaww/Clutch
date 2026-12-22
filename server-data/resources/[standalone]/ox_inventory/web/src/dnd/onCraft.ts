import { store } from '../store';
import { DragSource, DropTarget } from '../typings';
import { isSlotWithItem } from '../helpers';
import { evaluateDrop } from '../helpers/grid';
import { Items } from '../store/items';
import { craftItem } from '../thunks/craftItem';

export const onCraft = (source: DragSource, target: DropTarget) => {
  const { inventory: state } = store.getState();

  const sourceInventory = state.rightInventory;
  const targetInventory = state.leftInventory;

  const sourceSlot = sourceInventory.items[source.item.slot - 1];

  if (!isSlotWithItem(sourceSlot)) throw new Error(`Item ${sourceSlot.slot} name === undefined`);

  if (sourceSlot.count === 0) return;

  const sourceData = Items[sourceSlot.name];

  if (sourceData === undefined) return console.error(`Item ${sourceSlot.name} data undefined!`);

  const count = state.itemAmount === 0 ? 1 : state.itemAmount;

  // Se o local escolhido não servir, o servidor posiciona o resultado no primeiro espaço livre.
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

  const toSlot = evaluation.ok && evaluation.mode !== 'swap' ? evaluation.slot : target.item.slot;
  const targetSlot = targetInventory.items[toSlot - 1];

  if (targetSlot === undefined) return console.error(`Target slot undefined`);

  store.dispatch(
    craftItem({
      fromSlot: sourceSlot.slot,
      fromType: sourceInventory.type,
      toSlot: targetSlot.slot,
      toType: targetInventory.type,
      count,
    })
  );
};
