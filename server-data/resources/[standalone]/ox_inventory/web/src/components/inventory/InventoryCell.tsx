import React from 'react';

/** Célula vazia da grelha (apenas visual; o alvo de drop é a própria grelha). */
const InventoryCell: React.FC<{ x: number; y: number }> = ({ x, y }) => (
  <div className="inventory-cell" style={{ gridColumn: x + 1, gridRow: y + 1 }} />
);

export default React.memo(InventoryCell);
