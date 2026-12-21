import { createSlice, PayloadAction } from '@reduxjs/toolkit';
import { SlotWithItem } from '../typings';

interface ContextMenuState {
  coords: {
    x: number;
    y: number;
  } | null;
  item: SlotWithItem | null;
  /** item cuja nota/etiqueta está a ser editada */
  note: SlotWithItem | null;
  /** painel da arma (enquanto Alt está pressionado): slot da arma no inventário do jogador */
  weaponPanel: { slot: number } | null;
}

const initialState: ContextMenuState = {
  coords: null,
  item: null,
  note: null,
  weaponPanel: null,
};

export const contextMenuSlice = createSlice({
  name: 'contextMenu',
  initialState,
  reducers: {
    openContextMenu(state, action: PayloadAction<{ item: SlotWithItem; coords: { x: number; y: number } }>) {
      state.coords = action.payload.coords;
      state.item = action.payload.item;
    },
    closeContextMenu(state) {
      state.coords = null;
    },
    openNoteDialog(state, action: PayloadAction<SlotWithItem>) {
      state.note = action.payload;
      state.coords = null;
    },
    closeNoteDialog(state) {
      state.note = null;
    },
    openWeaponPanel(state, action: PayloadAction<{ slot: number }>) {
      state.weaponPanel = action.payload;
    },
    closeWeaponPanel(state) {
      state.weaponPanel = null;
    },
  },
});

export const { openContextMenu, closeContextMenu, openNoteDialog, closeNoteDialog, openWeaponPanel, closeWeaponPanel } = contextMenuSlice.actions;

export default contextMenuSlice.reducer;
