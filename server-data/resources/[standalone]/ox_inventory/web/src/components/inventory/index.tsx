import React, { useState } from 'react';
import useNuiEvent from '../../hooks/useNuiEvent';
import InventoryControl from './InventoryControl';
import InventoryHotbar from './InventoryHotbar';
import { useAppDispatch, useAppSelector } from '../../store';
import { refreshSlots, setAdditionalMetadata, setClothing, setHotbar, setLeftLabel, setupInventory } from '../../store/inventory';
import { useExitListener } from '../../hooks/useExitListener';
import type { Inventory as InventoryProps } from '../../typings';
import RightInventory from './RightInventory';
import LeftInventory from './LeftInventory';
import Tooltip from '../utils/Tooltip';
import { closeTooltip } from '../../store/tooltip';
import InventoryContext from './InventoryContext';
import { closeContextMenu } from '../../store/contextMenu';
import Fade from '../utils/transitions/Fade';
import NoteDialog from './NoteDialog';
import WeaponPanel from './WeaponPanel';
import HotbarPanel from './HotbarPanel';
import ClothingPanel from './ClothingPanel';
import { useGridHotkeys } from '../../hooks/useGridHotkeys';

const Inventory: React.FC = () => {
  const [inventoryVisible, setInventoryVisible] = useState(false);
  const dispatch = useAppDispatch();
  const clear = useAppSelector((state) => state.inventory.rightInventory.type === 'menu' && !!state.inventory.rightInventory.clear);
  const uiTooltip = useAppSelector((state) => state.inventory.grid.tooltip);
  const uiContextMenu = useAppSelector((state) => state.inventory.grid.contextMenu);

  useNuiEvent<boolean>('setInventoryVisible', setInventoryVisible);
  useNuiEvent<false>('closeInventory', () => {
    setInventoryVisible(false);
    dispatch(closeContextMenu());
    dispatch(closeTooltip());
  });
  useExitListener(setInventoryVisible);
  useGridHotkeys();

  useNuiEvent<{
    leftInventory?: InventoryProps;
    rightInventory?: InventoryProps;
  }>('setupInventory', (data) => {
    dispatch(setupInventory(data));
    !inventoryVisible && setInventoryVisible(true);
  });

  useNuiEvent<string>('setLeftLabel', (label) => dispatch(setLeftLabel(label)));

  useNuiEvent('setHotbar', (data) => dispatch(setHotbar(data)));

  useNuiEvent('setClothing', (data) => dispatch(setClothing(data)));

  useNuiEvent('refreshSlots', (data) => dispatch(refreshSlots(data)));

  useNuiEvent('displayMetadata', (data: Array<{ metadata: string; value: string }>) => {
    dispatch(setAdditionalMetadata(data));
  });

  return (
    <>
      <Fade in={inventoryVisible}>
        <div className={`inventory-wrapper${clear ? ' inventory-wrapper-clear' : ''}`}>
          <div className="inventory-panel-holder">
            <HotbarPanel />
            <div className="inventory-panel">
            <LeftInventory />
            <InventoryControl />
            <RightInventory />
            </div>
            <ClothingPanel />
          </div>
          {uiTooltip && <Tooltip />}
          {uiContextMenu && <InventoryContext />}
          <NoteDialog />
          <WeaponPanel />
        </div>
      </Fade>
      <InventoryHotbar />
    </>
  );
};

export default Inventory;
