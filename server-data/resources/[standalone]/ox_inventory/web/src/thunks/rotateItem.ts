import { createAsyncThunk } from '@reduxjs/toolkit';
import { rotateSlot } from '../store/inventory';
import { fetchNui } from '../utils/fetchNui';

/**
 * Roda um item no sítio. A rotação é aplicada de imediato (otimista); se o servidor a recusar,
 * o estado anterior é restaurado pelo matcher `isRejected` do slice.
 */
export const rotateItem = createAsyncThunk(
  'inventory/rotateItem',
  async (data: { inventory: string; slot: number; rot: number }, { rejectWithValue, dispatch }) => {
    dispatch(rotateSlot(data));

    try {
      const response = await fetchNui<boolean>('rotateItem', { type: data.inventory, slot: data.slot, rot: data.rot });

      if (response === false) return rejectWithValue(response);
    } catch (error) {
      return rejectWithValue(false);
    }
  }
);
