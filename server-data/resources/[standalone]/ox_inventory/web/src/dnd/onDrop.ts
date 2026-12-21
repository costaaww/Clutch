import { canStack, getTargetInventory, isSlotWithItem } from '../helpers';
import { evaluateDrop, findSpot } from '../helpers/grid';
import { validateMove } from '../thunks/validateItems';
import { store } from '../store';
import { DragSource, DropTarget, InventoryType, SlotWithItem } from '../typings';
import { moveSlots, stackSlots, swapSlots } from '../store/inventory';
import { Items } from '../store/items';

export const onDrop = (source: DragSource, target?: DropTarget) => {
  const { inventory: state } = store.getState();

  const { sourceInventory, targetInventory } = getTargetInventory(state, source.inventory, target?.inventory);

  const sourceSlot = sourceInventory.items[source.item.slot - 1] as SlotWithItem;

  const sourceData = Items[sourceSlot.name];

  if (sourceData === undefined) return console.error(`${sourceSlot.name} item data undefined!`);

  // If dragging from container slot
  if (sourceSlot.metadata?.container !== undefined) {
    // Prevent storing container in container
    if (targetInventory.type === InventoryType.CONTAINER)
      return console.log(`Cannot store container ${sourceSlot.name} inside another container`);

    // Prevent dragging of container slot when opened
    if (state.rightInventory.id === sourceSlot.metadata.container)
      return console.log(`Cannot move container ${sourceSlot.name} when opened`);
  }

  const count =
    state.shiftPressed && sourceSlot.count > 1 && sourceInventory.type !== 'shop'
      ? Math.floor(sourceSlot.count / 2)
      : state.itemAmount === 0 || state.itemAmount > sourceSlot.count
        ? sourceSlot.count
        : state.itemAmount;

  let toSlotNumber: number;
  let rot = sourceSlot.rot ?? 0;
  let mode: 'move' | 'swap' | 'stack';

  if (target) {
    // Drop com o rato: a posição vem da avaliação da grelha (o servidor volta a validar tudo).
    const evaluation = evaluateDrop({
      state,
      sourceType: source.inventory,
      sourceSlot: source.item.slot,
      targetType: target.inventory,
      hoveredSlot: target.item.slot,
      rot: target.rot ?? rot,
      grab: target.grab ?? source.grab,
      startRot: source.startRot,
      count,
    });

    if (!evaluation.ok) return;

    toSlotNumber = evaluation.slot;
    rot = evaluation.rot;
    mode = evaluation.mode;
  } else {
    // Mover automaticamente (CTRL + clique, botão "Largar"): stack existente ou primeiro espaço livre.
    const sameInventory = targetInventory.id === sourceInventory.id;
    const stackTarget = sourceData.stack
      ? targetInventory.items.find(
          (slot) =>
            isSlotWithItem(slot) &&
            canStack(sourceSlot, slot) &&
            !(sameInventory && slot.slot === sourceSlot.slot)
        )
      : undefined;

    if (stackTarget) {
      toSlotNumber = stackTarget.slot;
      mode = 'stack';
    } else {
      const spot = findSpot(targetInventory, sourceSlot.name, {
        rot,
        allowRotate: true,
        ignore: sameInventory && count >= sourceSlot.count ? [sourceSlot.slot] : [],
      });

      if (!spot) return console.error('No free space in the target inventory!');

      toSlotNumber = spot.slot;
      rot = spot.rot;
      mode = 'move';
    }
  }

  const targetSlot = targetInventory.items[toSlotNumber - 1];

  if (targetSlot === undefined) return console.error('Target slot undefined!');

  // If dropping on container slot when opened
  if (targetSlot.metadata?.container !== undefined && state.rightInventory.id === targetSlot.metadata.container)
    return console.log(`Cannot swap item ${sourceSlot.name} with container ${targetSlot.name} when opened`);

  const data = {
    fromSlot: sourceSlot,
    toSlot: targetSlot,
    fromType: sourceInventory.type,
    toType: targetInventory.type,
    count: count,
    rot,
  };

  store.dispatch(
    validateMove({
      ...data,
      fromSlot: sourceSlot.slot,
      toSlot: targetSlot.slot,
    })
  );

  if (mode === 'stack') {
    store.dispatch(
      stackSlots({
        ...data,
        toSlot: targetSlot as SlotWithItem,
      })
    );
  } else if (mode === 'swap') {
    store.dispatch(
      swapSlots({
        ...data,
        toSlot: targetSlot as SlotWithItem,
      })
    );
  } else {
    store.dispatch(moveSlots(data));
  }
};
