import React from 'react';
import { useAppSelector } from '../../store';
import { selectLeftInventory, selectRightInventory } from '../../store/inventory';
import { getGridHeight, getGridWidth } from '../../helpers/grid';
import { fetchNui } from '../../utils/fetchNui';

/** Menu de botões (inventário secundário "menu"): mesmo tamanho da grelha do jogador. */
const MenuPanel: React.FC = () => {
  const inventory = useAppSelector(selectRightInventory);
  const left = useAppSelector(selectLeftInventory);
  const cols = getGridWidth(left);
  const rows = getGridHeight(left);

  return (
    <div className="inventory-grid-wrapper menu-wrapper" style={{ ['--cols' as string]: cols, ['--rows' as string]: rows } as React.CSSProperties}>
      <div className="inventory-grid-header-wrapper">
        <p>{inventory.label}</p>
      </div>
      <div className="menu-body">
        {(inventory.menu ?? []).map((option, index) => (
          <button
            key={`${index}-${option.label}`}
            className="menu-option"
            disabled={option.disabled}
            onClick={() => fetchNui('menuSelect', { index: index + 1 })}
          >
            {option.icon && <span className="menu-option-icon">{option.icon}</span>}
            <span className="menu-option-text">
              <span className="menu-option-label">{option.label}</span>
              {option.description && <span className="menu-option-description">{option.description}</span>}
            </span>
          </button>
        ))}
      </div>
    </div>
  );
};

export default MenuPanel;
