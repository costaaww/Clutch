import React from 'react';
import { useAppSelector } from '../../store';
import { Locale } from '../../store/locale';
import { fetchNui } from '../../utils/fetchNui';
import ClothingIcon from './ClothingIcons';

/** Barra de roupa: clicar numa peça tira/põe essa peça (estilo seletor de roupa do ghud). */
const ClothingPanel: React.FC = () => {
  const pieces = useAppSelector((state) => state.inventory.clothing);

  if (!pieces.length) return null;

  return (
    <div className="clothing-panel">
      <p className="clothing-panel-title">{Locale.ui_clothing || 'Roupa'}</p>
      <div className="clothing-panel-grid">
        {pieces.map((piece) => (
          <button
            key={piece.id}
            className={`clothing-piece clothing-piece-${piece.state}`}
            title={piece.label}
            onClick={() => fetchNui('toggleClothing', { id: piece.id })}
          >
            <ClothingIcon id={piece.id} />
          </button>
        ))}
      </div>
    </div>
  );
};

export default ClothingPanel;
