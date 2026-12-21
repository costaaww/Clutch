import InventoryGrid from './InventoryGrid';
import CraftingPanel from './CraftingPanel';
import MenuPanel from './MenuPanel';
import GaragePanel from './GaragePanel';
import BankPanel from './BankPanel';
import MarketPanel from './MarketPanel';
import { useAppSelector } from '../../store';
import { selectRightInventory } from '../../store/inventory';

const RightInventory: React.FC = () => {
  const rightInventory = useAppSelector(selectRightInventory);

  if (rightInventory.type === 'menu') return <MenuPanel />;

  if (rightInventory.type === 'garage') return <GaragePanel />;

  if (rightInventory.type === 'bank') return <BankPanel />;

  if (rightInventory.type === 'market') return <MarketPanel />;

  if (rightInventory.type === 'crafting') return <CraftingPanel />;

  return <InventoryGrid inventory={rightInventory} />;
};

export default RightInventory;
