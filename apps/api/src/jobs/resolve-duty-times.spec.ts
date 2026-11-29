import { DutyType } from '@vitacare/shared-constants';
import { resolveDutyTimes } from './jobs.service';

describe('resolveDutyTimes', () => {
  it('fixed shifts keep their own times and no ad-hoc length', () => {
    expect(resolveDutyTimes(DutyType.DAY_DUTY)).toEqual({ start: '08:00', end: '20:00', adhoc_hours: null });
    expect(resolveDutyTimes(DutyType.LIVE_IN)).toEqual({ start: null, end: null, adhoc_hours: null });
    // a stray ad-hoc length on a fixed shift is dropped
    expect(resolveDutyTimes(DutyType.NIGHT_DUTY, 4, '10:00').adhoc_hours).toBeNull();
  });

  it('ad-hoc: start is the chosen time and end is start plus hours', () => {
    expect(resolveDutyTimes(DutyType.ADHOC, 4, '10:30')).toEqual({ start: '10:30', end: '14:30', adhoc_hours: 4 });
    expect(resolveDutyTimes(DutyType.ADHOC, 1, '09:00')).toEqual({ start: '09:00', end: '10:00', adhoc_hours: 1 });
  });

  it('ad-hoc ending after midnight wraps', () => {
    expect(resolveDutyTimes(DutyType.ADHOC, 8, '20:00').end).toBe('04:00');
  });

  it('ad-hoc needs a valid length and time of day', () => {
    expect(() => resolveDutyTimes(DutyType.ADHOC)).toThrow();
    expect(() => resolveDutyTimes(DutyType.ADHOC, 3, '10:00')).toThrow();
    expect(() => resolveDutyTimes(DutyType.ADHOC, 2, '25:00')).toThrow();
    expect(() => resolveDutyTimes(DutyType.ADHOC, 2)).toThrow();
  });

  it('an edit that omits them keeps the stored ad-hoc values', () => {
    expect(resolveDutyTimes(DutyType.ADHOC, undefined, undefined, { adhoc_hours: 2, start_time: '17:00:00' })).toEqual({
      start: '17:00',
      end: '19:00',
      adhoc_hours: 2,
    });
  });
});
