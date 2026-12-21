import { createSlice, current, isFulfilled, isPending, isRejected, PayloadAction } from '@reduxjs/toolkit';
import type { RootState } from '.';
import {
  moveSlotsReducer,
  refreshSlotsReducer,
  setupInventoryReducer,
  stackSlotsReducer,
  swapSlotsReducer,
} from '../reducers';
import { ClothingPiece, CraftXp, GridSettings, HotbarRef, State } from '../typings';

const initialState: State = {
  leftInventory: {
    id: '',
    type: '',
    slots: 0,
    maxWeight: 0,
    items: [],
  },
  rightInventory: {
    id: '',
    type: '',
    slots: 0,
    maxWeight: 0,
    items: [],
  },
  additionalMetadata: new Array(),
  hotbar: [],
  clothing: [],
  itemAmount: 0,
  shiftPressed: false,
  isBusy: false,
  drag: null,
  hover: null,
  grid: {
    enabled: true,
    allowRotation: true,
    weightEnabled: true,
    ammoEnabled: false,
    contextMenu: false,
    tooltip: false,
    weaponPanel: true,
    autoSort: true,
    autoSortRotation: true,
    metadata: { maxLabel: 40, maxDescription: 200 },
  },
};

export const inventorySlice = createSlice({
  name: 'inventory',
  initialState,
  reducers: {
    stackSlots: stackSlotsReducer,
    swapSlots: swapSlotsReducer,
    setupInventory: setupInventoryReducer,
    setLeftLabel: (state, action: PayloadAction<string>) => {
      state.leftInventory.label = action.payload;
    },
    moveSlots: moveSlotsReducer,
    refreshSlots: refreshSlotsReducer,
    setAdditionalMetadata: (state, action: PayloadAction<Array<{ metadata: string; value: string }>>) => {
      const metadata = [];

      for (let i = 0; i < action.payload.length; i++) {
        const entry = action.payload[i];
        if (!state.additionalMetadata.find((el) => el.value === entry.value)) metadata.push(entry);
      }

      state.additionalMetadata = [...state.additionalMetadata, ...metadata];
    },
    setItemAmount: (state, action: PayloadAction<number>) => {
      state.itemAmount = action.payload;
    },
    setShiftPressed: (state, action: PayloadAction<boolean>) => {
      state.shiftPressed = action.payload;
    },
    setDrag: (state, action: PayloadAction<State['drag']>) => {
      state.drag = action.payload;
    },
    setDragRot: (state, action: PayloadAction<number>) => {
      if (state.drag) state.drag.rot = action.payload;
    },
    setHover: (state, action: PayloadAction<State['hover']>) => {
      state.hover = action.payload;
    },
    setHotbar: (state, action: PayloadAction<(HotbarRef | false)[]>) => {
      state.hotbar = Array.isArray(action.payload) ? action.payload : [];
    },
    setClothing: (state, action: PayloadAction<ClothingPiece[]>) => {
      state.clothing = Array.isArray(action.payload) ? action.payload : [];
    },
    setCraftXp: (state, action: PayloadAction<CraftXp>) => {
      if (state.rightInventory.type === 'crafting') state.rightInventory.xp = action.payload;
    },
    setGridSettings: (state, action: PayloadAction<GridSettings>) => {
      state.grid = action.payload;
    },
    rotateSlot: (state, action: PayloadAction<{ inventory: string; slot: number; rot: number }>) => {
      const { inventory, slot, rot } = action.payload;
      const target = inventory === 'player' ? state.leftInventory : state.rightInventory;
      const item = target.items[slot - 1];

      if (item?.name) item.rot = rot === 1 ? 1 : undefined;
    },
    setContainerWeight: (state, action: PayloadAction<number>) => {
      const container = state.leftInventory.items.find((item) => item.metadata?.container === state.rightInventory.id);

      if (!container) return;

      container.weight = action.payload;
    },
  },
  extraReducers: (builder) => {
    builder.addMatcher(isPending, (state) => {
      state.isBusy = true;

      state.history = {
        leftInventory: current(state.leftInventory),
        rightInventory: current(state.rightInventory),
      };
    });
    builder.addMatcher(isFulfilled, (state) => {
      state.isBusy = false;
    });
    builder.addMatcher(isRejected, (state) => {
      if (state.history && state.history.leftInventory && state.history.rightInventory) {
        state.leftInventory = state.history.leftInventory;
        state.rightInventory = state.history.rightInventory;
      }
      state.isBusy = false;
    });
  },
});

export const {
  setAdditionalMetadata,
  setItemAmount,
  setShiftPressed,
  setDrag,
  setDragRot,
  setHover,
  setGridSettings,
  setCraftXp,
  setHotbar,
  setLeftLabel,
  setClothing,
  rotateSlot,
  setupInventory,
  swapSlots,
  moveSlots,
  stackSlots,
  refreshSlots,
  setContainerWeight,
} = inventorySlice.actions;
export const selectLeftInventory = (state: RootState) => state.inventory.leftInventory;
export const selectRightInventory = (state: RootState) => state.inventory.rightInventory;
export const selectItemAmount = (state: RootState) => state.inventory.itemAmount;
export const selectIsBusy = (state: RootState) => state.inventory.isBusy;

export default inventorySlice.reducer;
