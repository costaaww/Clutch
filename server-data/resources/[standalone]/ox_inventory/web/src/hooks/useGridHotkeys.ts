import { useEffect } from 'react';
import { store, useAppDispatch } from '../store';
import { setDragRot } from '../store/inventory';
import { Items } from '../store/items';
import { canRotateInPlace, HOTBAR_SLOTS } from '../helpers/grid';
import { rotateItem } from '../thunks/rotateItem';
import { closeWeaponPanel, openWeaponPanel } from '../store/contextMenu';
import { isSlotWithItem } from '../helpers';
import { fetchNui } from '../utils/fetchNui';

/**
 * Tecla R:
 * - durante um arrasto, roda o item que está a ser arrastado (o preview atualiza-se);
 * - sobre um item (sem arrastar), roda-o no sítio se houver espaço (o servidor confirma).
 * Teclas 1 a 5, com o rato sobre um item do jogador: põem-no no atalho com esse número (o mesmo que arrastá-lo para lá).
 */
export const useGridHotkeys = () => {
  const dispatch = useAppDispatch();

  useEffect(() => {
    // Alt pressionado com o rato sobre uma arma: mostra o painel (balas + componentes) enquanto durar
    const altHandler = (event: KeyboardEvent) => {
      if (event.key !== 'Alt' || event.repeat) return;

      event.preventDefault();

      const root = store.getState();
      const state = root.inventory;

      if (!state.grid.weaponPanel) return;

      if (root.contextMenu.weaponPanel) return;

      const hover = state.hover;

      if (!hover || hover.inventory !== 'player' || state.drag) return;

      const item = state.leftInventory.items[hover.slot - 1];

      if (!item || !isSlotWithItem(item) || !Items[item.name]?.ammoName) return;

      dispatch(openWeaponPanel({ slot: item.slot }));
    };

    // largar o Alt (ou perder o foco) fecha o painel
    const altUp = (event: KeyboardEvent) => {
      if (event.key === 'Alt') dispatch(closeWeaponPanel());
    };
    const blurHandler = () => dispatch(closeWeaponPanel());

    window.addEventListener('keydown', altHandler);
    window.addEventListener('keyup', altUp);
    window.addEventListener('blur', blurHandler);

    const handler = (event: KeyboardEvent) => {
      if (event.repeat || event.ctrlKey || event.altKey || event.metaKey) return;
      if (event.key !== 'r' && event.key !== 'R') return;

      const target = event.target as HTMLElement | null;

      if (target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable)) return;

      const state = store.getState().inventory;

      if (!state.grid.enabled || !state.grid.allowRotation) return;

      if (state.drag) {
        if (Items[state.drag.name]?.canRotate) dispatch(setDragRot(state.drag.rot === 1 ? 0 : 1));

        return;
      }

      if (state.hover && !state.isBusy) {
        const inventory = state.hover.inventory === 'player' ? state.leftInventory : state.rightInventory;
        const rot = canRotateInPlace(inventory, state.hover.slot);

        if (rot === undefined) return;

        dispatch(rotateItem({ inventory: state.hover.inventory, slot: state.hover.slot, rot }));
      }
    };

    const hotbarHandler = (event: KeyboardEvent) => {
      if (event.repeat || event.ctrlKey || event.altKey || event.metaKey) return;

      const index = Number(/^(?:Digit|Numpad)(\d)$/.exec(event.code)?.[1]);

      if (!index || index > HOTBAR_SLOTS) return;

      const target = event.target as HTMLElement | null;

      if (target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable)) return;

      const state = store.getState().inventory;

      if (state.drag || state.hover?.inventory !== 'player') return;

      const item = state.leftInventory.items[state.hover.slot - 1];

      if (!item || !isSlotWithItem(item)) return;

      const serial = item.metadata?.serial;

      fetchNui('setHotbar', { index, name: item.name, slot: item.slot, serial: typeof serial === 'string' ? serial : undefined });
    };

    window.addEventListener('keydown', handler);
    window.addEventListener('keydown', hotbarHandler);

    return () => {
      window.removeEventListener('keydown', hotbarHandler);
      window.removeEventListener('keydown', handler);
      window.removeEventListener('keydown', altHandler);
      window.removeEventListener('keyup', altUp);
      window.removeEventListener('blur', blurHandler);
    };
  }, [dispatch]);
};
