import { META_UPGRADES } from './catalog';
import { ChampionId, MetaUpgradeId } from './types';

export interface MetaSaveData {
  gold: number;
  selectedChampion: ChampionId;
  upgrades: Record<MetaUpgradeId, number>;
  totalRuns: number;
  victories: number;
  bestKills: number;
}

const STORAGE_KEY = 'anima_swarm_25d_save_v1';

export function createDefaultMetaSave(): MetaSaveData {
  return {
    gold: 200, // Starter stipend so new players can try 1-2 lobby upgrades right away
    selectedChampion: 'jinx',
    upgrades: {
      meta_exp: 0,
      meta_haste: 0,
      meta_damage: 0,
      meta_health: 0,
      meta_speed: 0,
      meta_crit: 0,
      meta_anima_power: 0,
    },
    totalRuns: 0,
    victories: 0,
    bestKills: 0,
  };
}

export function loadMetaSave(): MetaSaveData {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return createDefaultMetaSave();
    const parsed = JSON.parse(raw) as Partial<MetaSaveData>;
    const defaults = createDefaultMetaSave();
    return {
      ...defaults,
      ...parsed,
      upgrades: {
        ...defaults.upgrades,
        ...(parsed.upgrades ?? {}),
      },
    };
  } catch {
    return createDefaultMetaSave();
  }
}

export function saveMetaSave(data: MetaSaveData): void {
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(data));
  } catch {
    // Ignore storage quota errors in restricted environments
  }
}

export function getMetaUpgradeCost(id: MetaUpgradeId, currentLevel: number): number {
  const def = META_UPGRADES.find((u) => u.id === id)!;
  return def.baseCost + currentLevel * def.costStep;
}

export function canPurchaseMetaUpgrade(save: MetaSaveData, id: MetaUpgradeId): boolean {
  const def = META_UPGRADES.find((u) => u.id === id);
  if (!def) return false;
  const level = save.upgrades[id] ?? 0;
  if (def.maxLevel > 0 && level >= def.maxLevel) return false;
  return save.gold >= getMetaUpgradeCost(id, level);
}
