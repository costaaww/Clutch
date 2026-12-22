import React from 'react';

/**
 * Imagem do item dentro do seu retângulo na grelha.
 * A imagem fica SEMPRE na mesma orientação: quando o item é rodado (R) só o retângulo (largura x altura) muda,
 * a imagem não gira — é redesenhada para caber no novo retângulo.
 */
const ItemImage: React.FC<{ url?: string; w: number; h: number; rot?: number }> = ({ url, w, h }) => (
  <div
    className="item-image"
    style={{
      width: `calc(var(--cell) * ${w})`,
      height: `calc(var(--cell) * ${h})`,
      backgroundImage: url ? `url(${url})` : 'none',
      transform: 'translate(-50%, -50%)',
    }}
  />
);

export default React.memo(ItemImage);
