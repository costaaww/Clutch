import React, { useState } from 'react';
import { getItemUrl, isSlotWithItem } from '../../helpers';
import useNuiEvent from '../../hooks/useNuiEvent';
import { Items } from '../../store/items';
import WeightBar from '../utils/WeightBar';
import { useAppSelector } from '../../store';
import { selectLeftInventory } from '../../store/inventory';
import { getHotbarSlots } from '../../helpers/grid';
import { SlotWithItem } from '../../typings';
import SlideUp from '../utils/transitions/SlideUp';

const InventoryHotbar: React.FC = () => {
  const [hotbarVisible, setHotbarVisible] = useState(false);
  const inventory = useAppSelector(selectLeftInventory);
  const weightEnabled = useAppSelector((state) => state.inventory.grid.weightEnabled);
  const refs = useAppSelector((state) => state.inventory.hotbar);
  const hotbarSlots = getHotbarSlots(inventory, refs);
  // 5 posições fixas: cada tecla aponta para o item ligado ao atalho (sempre na mesma tecla)
  const items = Array.from({ length: 5 }, (_, i) => inventory.items[(hotbarSlots[i] || 0) - 1] ?? { slot: -(i + 1) });

  // fica visível até carregares outra vez na tecla (sem desaparecer sozinho)
  useNuiEvent('toggleHotbar', () => setHotbarVisible((visible) => !visible));

  return (
    <SlideUp in={hotbarVisible}>
      <div className="hotbar-container">
        {items.map((item, position) => (
          <div
            className="hotbar-item-slot"
            style={{
              backgroundImage: `url(${item?.name ? getItemUrl(item as SlotWithItem) : 'none'}`,
            }}
            key={`hotbar-${position}`}
          >
            {isSlotWithItem(item) && (
              <div className="item-slot-wrapper">
                <div className="hotbar-slot-header-wrapper">
                  <div className="inventory-slot-number">{position + 1}</div>
                  <div className="item-slot-info-wrapper">
                    <p>
                      {weightEnabled && item.weight > 0
                        ? item.weight >= 1000
                          ? `${(item.weight / 1000).toLocaleString('en-us', {
                              minimumFractionDigits: 2,
                            })}kg `
                          : `${item.weight.toLocaleString('en-us', {
                              minimumFractionDigits: 0,
                            })}g `
                        : ''}
                    </p>
                    <p>
                      {item.metadata?.ammoInClip !== undefined && Items[item.name]?.ammoName
                        ? `${item.metadata.ammoInClip}/${Math.max(0, (item.metadata.ammo ?? 0) - item.metadata.ammoInClip)}`
                        : item.count
                          ? item.count.toLocaleString('en-us')
                          : ''}
                    </p>
                  </div>
                </div>
                <div>
                  {item?.durability !== undefined && <WeightBar percent={item.durability} durability />}
                  <div className="inventory-slot-label-box">
                    <div className="inventory-slot-label-text">
                      {item.metadata?.label ? item.metadata.label : Items[item.name]?.label || item.name}
                    </div>
                  </div>
                </div>
              </div>
            )}
          </div>
        ))}
      </div>
    </SlideUp>
  );
};

export default InventoryHotbar;
