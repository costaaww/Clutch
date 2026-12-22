import React from 'react';
import { useDrop } from 'react-dnd';
import { useAppSelector } from '../../store';
import { selectLeftInventory } from '../../store/inventory';
import { DragSource, HotbarRef, InventoryType } from '../../typings';
import { getItemUrl, isSlotWithItem } from '../../helpers';
import { findHotbarSlot, HOTBAR_SLOTS } from '../../helpers/grid';
import { Items } from '../../store/items';
import { Locale } from '../../store/locale';
import { fetchNui } from '../../utils/fetchNui';
import { store } from '../../store';

const HotbarSlot: React.FC<{ index: number; reference: HotbarRef | false }> = ({ index, reference }) => {
  const left = useAppSelector(selectLeftInventory);
  const slot = findHotbarSlot(left, reference);
  const item = slot ? left.items[slot - 1] : undefined;
  const present = !!item && isSlotWithItem(item);

  // total do item no inventário (somando stacks), como nos atalhos clássicos
  const total = reference
    ? left.items.reduce((sum, it) => (isSlotWithItem(it) && it.name === reference.name ? sum + it.count : sum), 0)
    : 0;

  const [{ isOver }, drop] = useDrop<DragSource, void, { isOver: boolean }>(
    () => ({
      accept: 'SLOT',
      collect: (monitor) => ({ isOver: monitor.isOver() }),
      canDrop: (source) => source.inventory === InventoryType.PLAYER,
      drop: (source) => {
        if (source.inventory !== InventoryType.PLAYER) return;

        const dragged = store.getState().inventory.leftInventory.items[source.item.slot - 1];

        if (!dragged || !isSlotWithItem(dragged)) return;

        const serial = dragged.metadata?.serial;

        fetchNui('setHotbar', { index: index + 1, name: dragged.name, serial: typeof serial === 'string' ? serial : undefined });
      },
    }),
    [index]
  );

  const clear = (event: React.SyntheticEvent) => {
    event.preventDefault();
    event.stopPropagation();
    fetchNui('setHotbar', { index: index + 1 });
  };

  const name = reference ? reference.name : '';
  const isWeaponWithAmmo = present && item.metadata?.ammoInClip !== undefined && !!Items[name]?.ammoName;
  const label = item && isSlotWithItem(item) && item.metadata?.label ? item.metadata.label : Items[name]?.label || name;
  const url = reference ? getItemUrl(present ? (item as any) : name) : undefined;

  return (
    <div
      ref={(el) => {
        drop(el);
      }}
      className={`hotbar-panel-slot${isOver ? ' hotbar-panel-slot-over' : ''}${reference && !present ? ' hotbar-panel-slot-missing' : ''}`}
      onContextMenu={clear}
      onDoubleClick={clear}
    >
      <span className="hotbar-panel-number">{index + 1}</span>
      {reference && (
        <>
          <div className="hotbar-panel-image" style={{ backgroundImage: url ? `url(${url})` : 'none' }} />
          <span className="hotbar-panel-count">
            {isWeaponWithAmmo ? `${item.metadata?.ammoInClip}/${Math.max(0, (item.metadata?.ammo ?? 0) - (item.metadata?.ammoInClip ?? 0))}` : total.toLocaleString('en-us')}
          </span>
          <div className="hotbar-panel-label">{label}</div>
        </>
      )}
    </div>
  );
};

/** Barra de atalhos (teclas 1-5): arrasta um item para aqui para criar uma referência — o item não sai do inventário. */
const HotbarPanel: React.FC = () => {
  const refs = useAppSelector((state) => state.inventory.hotbar);

  return (
    <div className="hotbar-panel">
      <p className="hotbar-panel-title">{Locale.ui_hotbar || 'Atalhos'}</p>
      {Array.from({ length: HOTBAR_SLOTS }, (_, i) => (
        <HotbarSlot key={i} index={i} reference={refs[i] || false} />
      ))}
    </div>
  );
};

export default HotbarPanel;
