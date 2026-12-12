import dayjs from 'dayjs';
import { DateTimeService } from '../services/DateTimeService';

/**
 * Formats the time since last watering into a human-readable string
 */
export const formatTimeSinceWatering = (lastWateredDate?: string | null): { timeAgo: string; date: string | null } => {
  if (!lastWateredDate) {
    return { timeAgo: 'Never watered', date: null };
  }

  const wateredDate = dayjs(lastWateredDate);
  const timeAgo = DateTimeService.formatTimeAgo(lastWateredDate);
  const formattedDate = wateredDate.format('MMM D, YYYY');

  return { timeAgo, date: formattedDate };
};

export type WateringUrgency = 'never' | 'fresh' | 'soon' | 'due' | 'overdue';

/**
 * Buckets how long ago the plant was watered
 * - fresh: within 7 days
 * - soon: 8-14 days
 * - due: 15-17 days
 * - overdue: 18+ days
 */
export const getWateringUrgency = (lastWateredDate?: string | null): WateringUrgency => {
  if (!lastWateredDate) {
    return 'never';
  }

  const daysSince = dayjs().diff(dayjs(lastWateredDate), 'day');

  if (daysSince <= 7) return 'fresh';
  if (daysSince <= 14) return 'soon';
  if (daysSince <= 17) return 'due';
  return 'overdue';
};

const URGENCY_COLORS: Record<Exclude<WateringUrgency, 'never'>, string> = {
  fresh: '#4CAF50', // Green - recently watered
  soon: '#FFC107', // Yellow - should water soon
  due: '#FF9800', // Orange - getting concerning
  overdue: '#F44336', // Red - urgent watering needed
};

/**
 * Returns a color based on how long ago the plant was watered
 */
export const getWateringStatusColor = (
  lastWateredDate: string | null | undefined,
  defaultColor: string
): string => {
  const urgency = getWateringUrgency(lastWateredDate);
  return urgency === 'never' ? defaultColor : URGENCY_COLORS[urgency];
};

export interface WateringTone {
  urgency: WateringUrgency;
  /** Pill background */
  background: string;
  /** Hairline outline, only for due/overdue */
  border: string | null;
  /** Label color; null means use the theme's secondary text color */
  text: string | null;
  icon: string;
  /** Fill the droplet icon */
  filledIcon: boolean;
  /** Use a heavier label weight */
  emphasized: boolean;
}

// Text shades are darkened (light theme) or lightened (dark theme) from the
// status colors so the label stays readable on the card surface.
const TONES: Record<'light' | 'dark', Record<Exclude<WateringUrgency, 'never'>, Omit<WateringTone, 'urgency'>>> = {
  light: {
    fresh: { background: '#4CAF501F', border: null, text: null, icon: '#43A047', filledIcon: false, emphasized: false },
    soon: { background: '#FFC1072E', border: null, text: '#8A6100', icon: '#E0A100', filledIcon: false, emphasized: true },
    due: { background: '#FF98002B', border: '#FF980073', text: '#B45309', icon: '#F57C00', filledIcon: false, emphasized: true },
    overdue: { background: '#F4433624', border: '#F4433680', text: '#C62828', icon: '#E53935', filledIcon: true, emphasized: true },
  },
  dark: {
    fresh: { background: '#66BB6A1F', border: null, text: null, icon: '#66BB6A', filledIcon: false, emphasized: false },
    soon: { background: '#FFC10726', border: null, text: '#FFD54F', icon: '#FFCA28', filledIcon: false, emphasized: true },
    due: { background: '#FF98002E', border: '#FF980073', text: '#FFA54F', icon: '#FF9800', filledIcon: false, emphasized: true },
    overdue: { background: '#F4433633', border: '#EF535080', text: '#FF8A80', icon: '#EF5350', filledIcon: true, emphasized: true },
  },
};

/**
 * Colors for the "last watered" pill: calm when recently watered, more
 * noticeable as the plant gets thirstier. Returns null for never-watered
 * plants so the caller can show its neutral style.
 */
export const getWateringTone = (
  lastWateredDate: string | null | undefined,
  isDark: boolean
): WateringTone | null => {
  const urgency = getWateringUrgency(lastWateredDate);
  if (urgency === 'never') return null;
  return { urgency, ...TONES[isDark ? 'dark' : 'light'][urgency] };
};

/**
 * Determines if a plant needs a new photo (no photo or last photo > 30 days ago)
 */
export const needsPhoto = (lastPhotoDate?: string | null): boolean => {
  if (!lastPhotoDate) {
    return true;
  }

  const now = dayjs();
  const photoDate = dayjs(lastPhotoDate);
  const daysSince = now.diff(photoDate, 'day');

  return daysSince >= 30;
};

/**
 * Calculates appropriate text color (black or white) based on background luminance
 */
export const getTextColorForBackground = (backgroundColor: string): string => {
  const hex = backgroundColor.replace('#', '');
  const r = parseInt(hex.substr(0, 2), 16);
  const g = parseInt(hex.substr(2, 2), 16);
  const b = parseInt(hex.substr(4, 2), 16);
  const luminance = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
  return luminance > 0.5 ? '#000000' : '#FFFFFF';
};
