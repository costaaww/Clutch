import { Locale } from '../store/locale';

type ItemRarity = 'common' | 'uncommon' | 'rare' | 'epic' | 'legendary';

const RARITY_COLORS: Record<string, string> = {
  uncommon: 'rgba(80, 200, 120, 0.85)',
  rare: 'rgba(70, 150, 230, 0.9)',
  epic: 'rgba(170, 100, 220, 0.95)',
  legendary: 'rgba(230, 170, 60, 1)',
};

export const rarityColor = (rarity?: ItemRarity | string) => RARITY_COLORS[rarity || ''] || undefined;

export const rarityLabel = (rarity?: ItemRarity | string) => {
  const key = `ui_rarity_${rarity || 'common'}`;
  return Locale[key] || rarity || 'common';
};

export const categoryLabel = (category?: string) => {
  if (!category) return undefined;
  return Locale[`ui_category_${category}`] || category;
};

export const equipSlotLabel = (equipSlot?: string) => {
  if (!equipSlot) return undefined;
  return Locale[`ui_equipslot_${equipSlot}`] || equipSlot;
};
