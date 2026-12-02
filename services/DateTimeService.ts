import AsyncStorage from '@react-native-async-storage/async-storage';
import dayjs from 'dayjs';
import { DateFormatValue, formatDateAs, resolveDateFormat } from '../constants/dateFormats';

export class DateTimeService {
  private static DEFAULT_TIME_FORMAT = '12';

  /**
   * The user's date format. `dateFormat` is only written when someone picks a
   * format in Settings, so a missing key means "never chose" and gets the default.
   */
  static async getDateFormat(): Promise<DateFormatValue> {
    try {
      return resolveDateFormat(await AsyncStorage.getItem('dateFormat'));
    } catch (error) {
      console.error('Failed to get date format:', error);
      return resolveDateFormat(null);
    }
  }

  static async getTimeFormat(): Promise<string> {
    try {
      const format = await AsyncStorage.getItem('timeFormat');
      return format || this.DEFAULT_TIME_FORMAT;
    } catch (error) {
      console.error('Failed to get time format:', error);
      return this.DEFAULT_TIME_FORMAT;
    }
  }

  static async formatDate(date: Date | string): Promise<string> {
    return formatDateAs(date, await this.getDateFormat());
  }

  static async formatTime(date: Date | string): Promise<string> {
    const dateObj = typeof date === 'string' ? new Date(date) : date;
    const format = await this.getTimeFormat();

    if (format === '24') {
      const hours = dateObj.getHours().toString().padStart(2, '0');
      const minutes = dateObj.getMinutes().toString().padStart(2, '0');
      return `${hours}:${minutes}`;
    } else {
      // 12-hour format
      let hours = dateObj.getHours();
      const minutes = dateObj.getMinutes().toString().padStart(2, '0');
      const ampm = hours >= 12 ? 'PM' : 'AM';
      hours = hours % 12;
      hours = hours || 12; // 0 should be 12
      return `${hours}:${minutes} ${ampm}`;
    }
  }

  static formatTimeSync(date: Date | string, format: string = '24'): string {
    const dateObj = typeof date === 'string' ? new Date(date) : date;

    if (format === '24') {
      const hours = dateObj.getHours().toString().padStart(2, '0');
      const minutes = dateObj.getMinutes().toString().padStart(2, '0');
      return `${hours}:${minutes}`;
    } else {
      // 12-hour format
      let hours = dateObj.getHours();
      const minutes = dateObj.getMinutes().toString().padStart(2, '0');
      const ampm = hours >= 12 ? 'PM' : 'AM';
      hours = hours % 12;
      hours = hours || 12; // 0 should be 12
      return `${hours}:${minutes} ${ampm}`;
    }
  }

  static async formatDateTime(date: Date | string): Promise<string> {
    const [formattedDate, formattedTime] = await Promise.all([
      this.formatDate(date),
      this.formatTime(date),
    ]);
    return `${formattedDate} ${formattedTime}`;
  }

  static formatTimeAgo(date: Date | string): string {
    const target = dayjs(date);
    const now = dayjs();

    // Normalize to start of day to avoid time-of-day issues
    const diffDays = now.startOf('day').diff(target.startOf('day'), 'day');

    if (diffDays === 0) {
      return 'Today';
    } else if (diffDays >= 1 && diffDays <= 20) {
      // Show days up to 20 days
      return `${diffDays} day${diffDays > 1 ? 's' : ''} ago`;
    } else if (diffDays >= 21 && diffDays <= 55) {
      // At 21 days (3 weeks), switch to showing weeks until 8 weeks (56 days)
      const weeks = Math.floor(diffDays / 7);
      return `${weeks} week${weeks > 1 ? 's' : ''} ago`;
    } else {
      // At 8 weeks (56 days), switch to months
      // Calculate actual months difference
      const targetYear = target.year();
      const targetMonth = target.month();
      const currentYear = now.year();
      const currentMonth = now.month();
      
      const monthsDiff = (currentYear - targetYear) * 12 + (currentMonth - targetMonth);
      
      if (monthsDiff < 12) {
        // Show months until 12 months
        if (monthsDiff === 0) {
          // If less than a month difference, calculate weeks
          const weeks = Math.floor(diffDays / 7);
          return `${weeks} week${weeks > 1 ? 's' : ''} ago`;
        } else {
          return `${monthsDiff} month${monthsDiff > 1 ? 's' : ''} ago`;
        }
      } else {
        // At 12 months, switch to years
        const yearsDiff = currentYear - targetYear;
        const adjustedMonthsDiff = currentMonth - targetMonth;
        
        if (adjustedMonthsDiff < 0) {
          const adjustedYears = yearsDiff - 1;
          const adjustedMonths = 12 + adjustedMonthsDiff;
          
          if (adjustedMonths === 0) {
            return `${adjustedYears} year${adjustedYears > 1 ? 's' : ''} ago`;
          } else {
            return `${adjustedYears} year${adjustedYears > 1 ? 's' : ''} ${adjustedMonths} month${adjustedMonths > 1 ? 's' : ''} ago`;
          }
        } else {
          if (adjustedMonthsDiff === 0) {
            return `${yearsDiff} year${yearsDiff > 1 ? 's' : ''} ago`;
          } else {
            return `${yearsDiff} year${yearsDiff > 1 ? 's' : ''} ${adjustedMonthsDiff} month${adjustedMonthsDiff > 1 ? 's' : ''} ago`;
          }
        }
      }
    }
  }
}
